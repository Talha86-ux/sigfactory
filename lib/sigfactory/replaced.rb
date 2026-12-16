# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"
require_relative "assigned"
require_relative "facts"
require_relative "results"

module Sigfactory
  # Finds the writes of an instance variable whose nil no one can read,
  # because a later `@x ||= v` in the same statements replaces it first:
  #
  #   @repo = Repo.where(name: name).first unless name.blank?
  #   @repo ||= Repo.new(attributes)
  #
  # The first write can store nil, but nothing reads @repo before the
  # second one gives it a value, so the variable's type need not hold the
  # nil of that write. Without this, the nil reaches every read of @repo
  # in the class, and every value built from those reads goes untyped.
  #
  # Only a controller's or a mailer's def counts, and only where no code of
  # its own runs after an action raised (the facts' after_raise): there an
  # error in between leaves the object for the exceptions app, which reads
  # none of its variables. A plain object's caller could rescue the error
  # and read the variable through a reader, so it is not counted.
  #
  # What runs between the two writes, and v itself, which runs while the
  # variable is nil, must not read it: no read of it, no yield or super,
  # no self handed on as a value, none of the calls that read every
  # variable (render and the like), and no app method that does any of
  # these, followed through the def each controller that runs the action
  # finds. A library method called on self counts as reading none of the
  # app's variables, as Assigned counts it, apart from EXPOSES.
  #
  # It is pure: the app's Ruby texts, read by Assigned::Code, and the
  # facts' controllers in, the places of those writes out. It knows Prism
  # and nothing of Steep or files.
  module Replaced
    # The calls on self that read every instance variable, or run code
    # sigfactory does not read.
    EXPOSES = %i[
      render render_to_string render_to_body view_assigns respond_with
      instance_variables instance_variable_get instance_values
      as_json to_json serializable_hash inspect
      send __send__ public_send method instance_eval instance_exec binding
    ].to_set.freeze #: Set[Symbol]

    # Each write, as [path, line, name], whose nil a later `||=` replaces
    # before anything can read it.
    # @rbs code: Assigned::Code
    # @rbs controllers: Array[Facts::Controller]
    #: (Assigned::Code, Array[Facts::Controller]) -> Set[[String, Integer, String]]
    def self.writes(code, controllers)
      found = Set.new #: Set[[String, Integer, String]]
      (code.classes.values + code.modules.values).each do |body|
        body.defs.each do |name, entry|
          hosts = controllers.select do |controller|
            place = controller.defined[name.to_s]
            place && place.path == entry.path && place.line == entry.node.location.start_line
          end
          next if hosts.empty? || hosts.any?(&:after_raise)

          Pairs.new(code, hosts).each(entry.node.body) { |write| found << [entry.path, write.location.start_line, write.name.to_s] }
        end
      end
      found
    end

    # The writes of each statement list of one def whose nil is replaced.
    class Pairs
      # @rbs @code: Assigned::Code
      # @rbs @hosts: Array[Facts::Controller]

      # @rbs code: Assigned::Code
      # @rbs hosts: Array[Facts::Controller]
      #: (Assigned::Code, Array[Facts::Controller]) -> void
      def initialize(code, hosts)
        @code = code
        @hosts = hosts
      end

      # @rbs node: Prism::Node?
      # @rbs &block: (Prism::InstanceVariableWriteNode) -> void
      #: (Prism::Node?) { (Prism::InstanceVariableWriteNode) -> void } -> void
      def each(node, &block)
        return if node.nil?
        # A nested def or class is not part of this def's run.
        return if node.is_a?(Prism::DefNode) || node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode) ||
                  node.is_a?(Prism::SingletonClassNode)

        statements(node.body, &block) if node.is_a?(Prism::StatementsNode)
        node.compact_child_nodes.each { each(_1, &block) }
      end

      private

      # @rbs list: Array[Prism::Node]
      # @rbs &block: (Prism::InstanceVariableWriteNode) -> void
      #: (Array[Prism::Node]) { (Prism::InstanceVariableWriteNode) -> void } -> void
      def statements(list, &block)
        list.each_with_index do |statement, index|
          write = write_of(statement) or next
          rest = list.drop(index + 1)
          at = rest.index { _1.is_a?(Prism::InstanceVariableOrWriteNode) && _1.name == write.name } or next
          replacing = rest.fetch(at) #: Prism::InstanceVariableOrWriteNode
          between = rest.take(at)
          next unless @hosts.all? { |host| (between + [replacing.value]).all? { quiet?(_1, nil, host, write.name, Set.new) } }

          yield write
        end
      end

      # The write a statement is: `@x = v`, alone or under a modifier if
      # or unless with no other branch.
      # @rbs statement: Prism::Node
      #: (Prism::Node) -> Prism::InstanceVariableWriteNode?
      def write_of(statement)
        inner = case statement
                when Prism::IfNode then statement.subsequent.nil? ? statement.statements : nil
                when Prism::UnlessNode then statement.else_clause.nil? ? statement.statements : nil
                else return statement.is_a?(Prism::InstanceVariableWriteNode) ? statement : nil
                end
        body = inner&.body || []
        only = body.first
        body.size == 1 && only.is_a?(Prism::InstanceVariableWriteNode) ? only : nil
      end

      # Whether running the node cannot read the variable.
      # @rbs node: Prism::Node
      # @rbs parent: Prism::Node?
      # @rbs host: Facts::Controller
      # @rbs name: Symbol
      # @rbs seen: Set[String]
      #: (Prism::Node, Prism::Node?, Facts::Controller, Symbol, Set[String]) -> bool
      def quiet?(node, parent, host, name, seen)
        case node
        when Prism::InstanceVariableReadNode, Prism::InstanceVariableOrWriteNode,
             Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableAndWriteNode
          return false if node.name == name
        when Prism::YieldNode, Prism::SuperNode, Prism::ForwardingSuperNode
          return false
        when Prism::SelfNode
          return parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node)
        when Prism::CallNode
          return false unless self_call_quiet?(node, host, name, seen)
        end
        node.compact_child_nodes.all? { quiet?(_1, node, host, name, seen) }
      end

      # A call on self reads the variable when it is one of EXPOSES, or when
      # the def the controller finds for it may.
      # @rbs node: Prism::CallNode
      # @rbs host: Facts::Controller
      # @rbs name: Symbol
      # @rbs seen: Set[String]
      #: (Prism::CallNode, Facts::Controller, Symbol, Set[String]) -> bool
      def self_call_quiet?(node, host, name, seen)
        return true unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
        return false if EXPOSES.include?(node.name)

        called = node.name.to_s
        place = host.defined[called] or return true
        return true unless seen.add?(called)

        found = (@code.classes.values + @code.modules.values).filter_map { _1.defs[node.name] }.find do |entry|
          entry.path == place.path && entry.node.location.start_line == place.line
        end
        found ? quiet?(found.node, nil, host, name, seen) : false
      end
    end

    # The writes with the nil of each replaced one taken out of its type,
    # and a write whose type was only nil left out.
    # @rbs assignments: Array[Results::Assignment]
    # @rbs replaced: Set[[String, Integer, String]]
    #: (Array[Results::Assignment], Set[[String, Integer, String]]) -> Array[Results::Assignment]
    def self.applied(assignments, replaced)
      return assignments if replaced.empty?

      assignments.filter_map do |write|
        next write unless replaced.include?([write.path, write.line, write.name])

        arms = Results.arms(write.type) - ["nil"]
        arms.empty? ? nil : write.with(type: Results.union(arms))
      end
    end
  end
end

# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"
require_relative "parameters"
require_relative "results"

module Sigfactory
  # Research, on only with SIGFACTORY_CURRENT_ATTRIBUTES=1: the reader of an
  # attribute of a subclass of ActiveSupport::CurrentAttributes, from every
  # write of it in the code sigfactory reads. It is pure: the attributes,
  # the calls the checker reached, and the names in the checked text in; a
  # decision for the reader on the instance and on the class out. It knows
  # no checker, no file, and no Rails.
  #
  # Active Support keeps an attribute in the one instance of the class for
  # the current execution context, which starts empty and is reset before
  # each request and each job, so a read gives a value some write stored
  # in that context, or nil. The writes are the calls of the attribute's
  # writer, on the instance or on the class, which hands it to the
  # instance. So the reader gives the union of what every such call
  # passes, with nil. It stands on the condition of the closed world
  # (Parameters::CLOSED_WORLD): no code outside the files sigfactory checks
  # writes the attribute. Every way in that the checker does not resolve
  # keeps the reader untyped: a writer the app defines itself, a call the
  # checker could not resolve, a name that something may call, a call of
  # the send family, and `set`, `attributes`, and `attributes=`, which
  # write attributes by a key that is a value.
  module CurrentAttributes
    # One attribute: the class, as the checker names it ("::Current"), the
    # reader's name, and why every write is not seen, nil when it is.
    Attribute = Data.define(
      :owner, #: String
      :name, #: String
      :open #: String?
    )

    # The methods that write attributes by a key that is a value.
    BY_KEY = %w[set attributes attributes=].freeze #: Array[String]

    LEFT = "so sigfactory leaves it untyped" #: String

    # The methods of a Hash that read it and give another value, never
    # the hash itself: a value used only so cannot be the store a key
    # writes into.
    READS = %w[[] fetch dig key? has_key? include? member? value? has_value? keys values size length count empty? any?
               none? all? each each_pair each_key each_value map flat_map filter_map select reject find detect min_by
               max_by sort_by sum to_a == !=].freeze #: Array[String]

    # Research (H11b): the lines of the text where every call of a reader
    # named `attributes` with a receiver and no argument gives a value that
    # is only read: the receiver of a method of READS, an operand of `||`
    # or `&&` whose value is so, or a local variable that is written with
    # it and whose every read in its def is so. Such a call cannot hand
    # out the attributes of a CurrentAttributes for a key to write, so an
    # untyped one leaves the readers closed.
    # @rbs path: String
    # @rbs text: String
    #: (String, String) -> Array[[String, Integer]]
    def self.read_only_lines(path, text)
      tree = Tree.new(parents: {}, scopes: {}, calls: [])
      root = Prism.parse(text).value
      index(tree, root, nil, root)
      lines = tree.calls.group_by { _1.location.start_line }
      lines.select { |_line, found| found.all? { read?(tree, _1, 0) } }.keys.map { [path, _1] }
    end

    # Each node's parent and the def it is written in, by object id, and
    # the calls of a reader named `attributes` with a receiver.
    Tree = Data.define(
      :parents, #: Hash[Integer, Prism::Node]
      :scopes, #: Hash[Integer, Prism::Node]
      :calls #: Array[Prism::CallNode]
    )

    # @rbs tree: Tree
    # @rbs node: Prism::Node
    # @rbs parent: Prism::Node?
    # @rbs scope: Prism::Node
    #: (Tree, Prism::Node, Prism::Node?, Prism::Node) -> void
    def self.index(tree, node, parent, scope)
      tree.parents[node.object_id] = parent if parent
      tree.scopes[node.object_id] = scope
      tree.calls << node if node.is_a?(Prism::CallNode) && node.name == :attributes && node.receiver && node.arguments.nil? && node.block.nil?
      inner = node.is_a?(Prism::DefNode) ? node : scope
      node.compact_child_nodes.each { index(tree, _1, node, inner) }
    end

    # Whether the value of the node is only read. depth bounds the walk
    # through operands and locals.
    # @rbs tree: Tree
    # @rbs node: Prism::Node
    # @rbs depth: Integer
    #: (Tree, Prism::Node, Integer) -> bool
    def self.read?(tree, node, depth)
      return false if depth > 8

      parent = tree.parents[node.object_id]
      case parent
      when Prism::CallNode
        parent.receiver.equal?(node) && READS.include?(parent.name.to_s)
      when Prism::StatementsNode
        # A statement list gives its last value; one in the middle is dropped.
        !parent.body.last.equal?(node) || read?(tree, parent, depth + 1)
      when Prism::OrNode, Prism::AndNode, Prism::ParenthesesNode
        read?(tree, parent, depth + 1)
      when Prism::LocalVariableWriteNode
        uses = [] #: Array[Prism::Node]
        local_uses(tree.scopes.fetch(node.object_id), parent.name, uses)
        uses.all? { _1.is_a?(Prism::LocalVariableReadNode) && read?(tree, _1, depth + 1) }
      else
        false
      end
    end

    # Every node in the scope that reads or writes the local variable,
    # other than its plain writes.
    # @rbs at: Prism::Node
    # @rbs name: Symbol
    # @rbs uses: Array[Prism::Node]
    #: (Prism::Node, Symbol, Array[Prism::Node]) -> void
    def self.local_uses(at, name, uses)
      case at
      when Prism::LocalVariableReadNode, Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode,
           Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode
        uses << at if at.name == name
      end
      at.compact_child_nodes.each { local_uses(_1, name, uses) }
    end

    # @rbs attributes: Array[Attribute]
    # @rbs calls: Array[Parameters::Call]
    # @rbs names: Array[Parameters::Name]
    # @rbs unchecked: Hash[String, String]
    # @rbs read_only: Array[[String, Integer]]
    #: (Array[Attribute], Array[Parameters::Call], Array[Parameters::Name], Hash[String, String], ?read_only: Array[[String, Integer]]) -> Array[Results::Decision]
    def self.decide(attributes, calls, names, unchecked, read_only: [])
      by_name = calls.group_by(&:name)
      attributes.flat_map do |attribute|
        type, reason = reader(attribute, by_name, calls, names, unchecked, read_only.to_set)
        [false, true].map do |singleton|
          Results::Decision.new(owner: attribute.owner, name: attribute.name, singleton:, type:, reason:, pure: false)
        end
      end
    end

    # @rbs attribute: Attribute
    # @rbs by_name: Hash[String, Array[Parameters::Call]]
    # @rbs calls: Array[Parameters::Call]
    # @rbs names: Array[Parameters::Name]
    # @rbs unchecked: Hash[String, String]
    # @rbs read_only: Set[[String, Integer]]
    #: (Attribute, Hash[String, Array[Parameters::Call]], Array[Parameters::Call], Array[Parameters::Name], Hash[String, String], Set[[String, Integer]]) -> [String?, String?]
    def self.reader(attribute, by_name, calls, names, unchecked, read_only)
      reason = opening(attribute, by_name, calls, names, unchecked, read_only)
      return [nil, reason] if reason

      writer = "#{attribute.name}="
      targets = ["#{attribute.owner}##{writer}", "#{attribute.owner}.#{writer}"]
      types = [] #: Array[String]
      by_name.fetch(writer, []).each do |call|
        next unless call.reached.intersect?(targets)

        value = call.arguments.first
        return [nil, "the call at #{call.path}:#{call.line} passes no plain value to #{writer}, #{LEFT}"] if value.nil? || call.spread
        return [nil, "the value written at #{call.path}:#{call.line} is untyped, #{LEFT}"] if Parameters::ANY.include?(value[1]) || value[1].include?("untyped")

        types << value[1]
      end
      return [nil, "no call the checker read writes #{attribute.name}, #{LEFT}"] if types.empty?

      [Results.union(types + ["nil"]), nil]
    end

    # The first way a write may come in that the checker does not show.
    # @rbs attribute: Attribute
    # @rbs by_name: Hash[String, Array[Parameters::Call]]
    # @rbs calls: Array[Parameters::Call]
    # @rbs names: Array[Parameters::Name]
    # @rbs unchecked: Hash[String, String]
    # @rbs read_only: Set[[String, Integer]]
    #: (Attribute, Hash[String, Array[Parameters::Call]], Array[Parameters::Call], Array[Parameters::Name], Hash[String, String], Set[[String, Integer]]) -> String?
    def self.opening(attribute, by_name, calls, names, unchecked, read_only)
      return "#{attribute.open}, #{LEFT}" if attribute.open

      writer = "#{attribute.name}="
      # The reader's own name only reads, as `attribute :user` itself names
      # it; a write by name spells the writer.
      named = names.find { %w[symbol string].include?(_1.how) && _1.name == writer }
      return "#{named.name} is named at #{named.path}:#{named.line}, and something may write it by that name, #{LEFT}" if named

      # A send with no receiver runs on the class it is written in; one with
      # a receiver is a call that `sent` weighs by the receiver's type.
      dynamic = names.find { %w[dynamic public].include?(_1.how) && _1.owner == attribute.owner && [nil, 1].include?(_1.passes) }
      return "a call at #{dynamic.path}:#{dynamic.line} names the method it calls at run time, #{LEFT}" if dynamic

      # A writer takes one argument, and a call with another count raises
      # before it writes, as Parameters.accepts? reads a public method.
      sent = calls.find { Parameters.by_name_on_any?(_1, Set[attribute.owner]) && (_1.spread || !_1.keywords.empty? || _1.arguments.size - 1 == 1) }
      return "a call of #{sent.name} at #{sent.path}:#{sent.line} names its method at run time, #{LEFT}" if sent

      open = by_name.fetch(writer, []).find { _1.kind != "typed" }
      return "the checker could not resolve the call at #{open.path}:#{open.line} (#{open.kind}), which may write it, #{LEFT}" if open

      BY_KEY.each do |name|
        keyed = by_name.fetch(name, []).find do |call|
          reaches = call.reached.any? { |target| target.start_with?("#{attribute.owner}#", "#{attribute.owner}.") }
          # An untyped reader whose value is only read writes no key (H11b).
          kept = name == "attributes" && call.arguments.empty? && read_only.include?([call.path, call.line])
          reaches || (call.kind != "typed" && !kept)
        end
        return "the call of #{name} at #{keyed.path}:#{keyed.line} may write attributes by key, #{LEFT}" if keyed
      end
      path = unchecked.fetch(writer, nil)
      return "#{path} names #{writer}, and the checker gave no answer for that file, #{LEFT}" if path

      nil
    end
  end
end

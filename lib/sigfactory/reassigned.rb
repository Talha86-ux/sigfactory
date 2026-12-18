# frozen_string_literal: true
# rbs_inline: enabled

require "prism"
require "set"

module Sigfactory
  # Pure: a Ruby text in, the lines of the defs whose result may read a
  # local the checker does not follow out, and the lines of the calls and
  # instance variable writes around each read of such a local. The checker keeps the type of a
  # local's first write past a write in a block, a lambda, a loop, a
  # rescue, or an ensure, and reports nothing, so `x = nil; items.each {
  # |i| x = i }; x` reads as nil. Results leaves such a def untyped, and
  # Workspace leaves untyped a value written to an instance variable or
  # passed to a method on a line around such a read. It knows Prism and
  # nothing of Steep, files, or Rails.
  #
  # The check is on the text, not on the checker's diagnostics: the checker
  # accepts the body at the wrong type without a word. It is wider than the
  # result's flow: a def that reads such a local anywhere counts, since a
  # value built from it, such as `[x]`, carries the same wrong type.
  module Reassigned
    # The nodes that open a scope of their own: what is written in them is
    # not a local of the def around them.
    SCOPES = [Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode].freeze #: Array[singleton(Prism::Node)]

    # The writes of a local that the walk counts, each with its depth.
    WRITES = [Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode,
              Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode].freeze #: Array[singleton(Prism::Node)]

    # The nodes that carry a value on to a call's argument or an instance
    # variable: what the checker reports a type for at the node's first line.
    CARRIERS = [Prism::CallNode, Prism::SuperNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOperatorWriteNode,
                Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode].freeze #: Array[singleton(Prism::Node)]

    # The writes that also read the local.
    READ_WRITES = [Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode].freeze #: Array[singleton(Prism::Node)]

    # What one def does with its locals: each local's writes, as whether the
    # write runs where the checker does not follow it, and the locals it
    # reads.
    class Locals
      attr_reader :writes #: Hash[Symbol, Array[bool]]
      # Each read, with the first lines of the nodes around it in the def.
      attr_reader :reads #: Hash[Symbol, Array[Array[Integer]]]

      #: () -> void
      def initialize
        @writes = Hash.new { |hash, key| hash[key] = [] }
        @reads = Hash.new { |hash, key| hash[key] = [] }
      end

      # The locals written more than once, once where the checker does not
      # follow the write, and read.
      #: () -> Array[Symbol]
      def unfollowed
        @writes.filter_map { |name, kinds| name if kinds.size > 1 && kinds.any? && @reads.key?(name) }
      end
    end

    # The defs a text holds such a local in, by their first lines, and the
    # first lines of the calls and the writes of instance variables around
    # each read of one.
    Found = Data.define(
      :defs, #: Array[Integer]
      :lines #: Set[Integer]
    )

    # The lines of the defs in text whose result may read such a local.
    # @rbs text: String
    #: (String) -> Array[Integer]
    def self.defs(text) = scan(text).defs

    # @rbs text: String
    #: (String) -> Found
    def self.scan(text)
      none = Found.new(defs: [], lines: Set.new)
      return none unless text.include?("def ")

      result = Prism.parse(text)
      return none unless result.success?

      defs = [] #: Array[Integer]
      lines = Set.new #: Set[Integer]
      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        queue.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::DefNode) && node.body

        locals = Locals.new
        walk(node.body, 0, false, retried?(node), locals, [])
        names = locals.unfollowed
        next if names.empty?

        defs << node.location.start_line
        names.each { |name| locals.reads.fetch(name).each { lines.merge(_1) } }
      end
      Found.new(defs: defs.sort, lines: lines)
    end

    # Whether the def holds a retry, which runs the body of its begin again.
    # @rbs node: Prism::DefNode
    #: (Prism::DefNode) -> bool
    def self.retried?(node)
      queue = [node.body] #: Array[Prism::Node?]
      while (each = queue.pop)
        return true if each.is_a?(Prism::RetryNode)

        queue.concat(each.compact_child_nodes) unless SCOPES.any? { each.is_a?(_1) }
      end
      false
    end

    # Records the def's own locals under node. depth counts the blocks and
    # lambdas around node inside the def, as Prism counts a local's depth;
    # again says that node may run after the code that follows it in the
    # text has run, or again. around holds the first lines of the calls and
    # the writes of instance variables around node in the def.
    # @rbs node: Prism::Node
    # @rbs depth: Integer
    # @rbs again: bool
    # @rbs retried: bool
    # @rbs locals: Locals
    # @rbs around: Array[Integer]
    #: (Prism::Node, Integer, bool, bool, Locals, Array[Integer]) -> void
    def self.walk(node, depth, again, retried, locals, around)
      return if SCOPES.any? { node.is_a?(_1) }

      around = [*around, node.location.start_line] if CARRIERS.any? { node.is_a?(_1) }
      own = ->(depth_of) { depth_of == depth }
      # A splat in `when` is a form the type checkers do not read, so the
      # writes are matched with `any?` as the carriers are.
      if node.is_a?(Prism::LocalVariableReadNode)
        locals.reads[node.name] << around if own.(node.depth)
      elsif WRITES.any? { node.is_a?(_1) }
        write = node #: Prism::LocalVariableWriteNode
        if own.(write.depth)
          locals.writes[write.name] << again
          locals.reads[write.name] << around if READ_WRITES.any? { node.is_a?(_1) }
        end
      end
      case node
      when Prism::BlockNode, Prism::LambdaNode
        node.compact_child_nodes.each { walk(_1, depth + 1, true, retried, locals, around) }
      when Prism::WhileNode, Prism::UntilNode, Prism::ForNode, Prism::RescueNode, Prism::EnsureNode
        node.compact_child_nodes.each { walk(_1, depth, true, retried, locals, around) }
      when Prism::RescueModifierNode
        walk(node.expression, depth, again, retried, locals, around)
        walk(node.rescue_expression, depth, true, retried, locals, around)
      when Prism::BeginNode
        node.compact_child_nodes.each { walk(_1, depth, again || (retried && !node.rescue_clause.nil?), retried, locals, around) }
      else
        node.compact_child_nodes.each { walk(_1, depth, again, retried, locals, around) }
      end
    end
  end
end

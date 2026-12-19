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
      attr_reader :writes #: Hash[Symbol, Array[Write]]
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
        @writes.filter_map { |name, writes| name if writes.size > 1 && writes.any?(&:again) && @reads.key?(name) }
      end
    end

    # One write of a local: whether it may run after the code that follows
    # it, where it starts (the line, and the column in characters, as the
    # checker counts it), and whether it is a target, as of a multiple
    # assignment, whose value is no one node.
    Write = Data.define(
      :again, #: bool
      :line, #: Integer
      :column, #: Integer
      :target #: bool
    )

    # Where a write starts.
    Place = Data.define(
      :line, #: Integer
      :column #: Integer
    )

    # One such local of a def: the def's first and last lines, the local's
    # name, its first write where the def writes it once where the checker
    # follows the write and that write comes first, nil otherwise, its other
    # writes, and the first lines of the calls and the writes of instance
    # variables around its reads.
    Check = Data.define(
      :line, #: Integer
      :last, #: Integer
      :name, #: String
      :first, #: Place?
      :again, #: Array[Place]
      :same, #: Array[Place]
      :lines #: Set[Integer]
    )

    # The type the checker gave the value of one write of a local. loose
    # says that the checker typed the value while a part of it is untyped,
    # as a branch of an if or an element of a hash literal, which the
    # checker's type leaves out: type is then untyped.
    LocalWrite = Data.define(
      :path, #: String
      :line, #: Integer
      :column, #: Integer
      :name, #: String
      :type, #: String
      :loose #: bool
    )

    class LocalWrite
      # @rbs path: String
      # @rbs line: Integer
      # @rbs column: Integer
      # @rbs name: String
      # @rbs type: String
      # @rbs loose: bool
      #: (path: String, line: Integer, column: Integer, name: String, type: String, ?loose: bool) -> void
      def initialize(path:, line:, column:, name:, type:, loose: false) = super
    end

    # The defs a text holds such a local in, by their first lines, and the
    # first lines of the calls and the writes of instance variables around
    # each read of one.
    Found = Data.define(
      :defs, #: Array[Integer]
      :lines, #: Set[Integer]
      :checks #: Array[Check]
    )

    # The lines of the defs in text whose result may read such a local.
    # @rbs text: String
    #: (String) -> Array[Integer]
    def self.defs(text) = scan(text).defs

    # The locals of a body that is no def, such as a block Ruby makes a
    # method of, that the checker keeps at the type of a first write past
    # a write it does not follow, as scan says for a def.
    # @rbs body: Prism::Node
    #: (Prism::Node) -> Array[Symbol]
    def self.unfollowed_in(body)
      locals = Locals.new
      walk(body, 0, false, false, locals, [])
      locals.unfollowed
    end

    # @rbs text: String
    #: (String) -> Found
    def self.scan(text)
      none = Found.new(defs: [], lines: Set.new, checks: [])
      return none unless text.include?("def ")

      result = Prism.parse(text)
      return none unless result.success?

      defs = [] #: Array[Integer]
      lines = Set.new #: Set[Integer]
      checks = [] #: Array[Check]
      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        queue.concat(node.compact_child_nodes)
        next unless node.is_a?(Prism::DefNode) && node.body

        locals = Locals.new
        walk(node.body, 0, false, retried?(node), locals, [])
        names = locals.unfollowed
        next if names.empty?

        defs << node.location.start_line
        tested = tested(node.body)
        names.each do |name|
          around = Set.new #: Set[Integer]
          locals.reads.fetch(name).each { around.merge(_1) }
          lines.merge(around)
          checks << check(node, name, locals.writes.fetch(name), around, tested)
        end
      end
      Found.new(defs: defs.sort, lines: lines, checks: checks.sort_by { [_1.line, _1.name] })
    end

# The defs that read a local with a loose write (LocalWrite#loose), at
# places, and the first lines of the calls and the writes of instance
# variables around each read. The checker carries the type it gave
# the write, which leaves out what the untyped part can be, to every
# read, so a value built from one is as wrong as the local.
# @rbs text: String
# @rbs places: Set[[Integer, Integer]]
#: (String, Set[[Integer, Integer]]) -> Found
def self.loose(text, places)
  none = Found.new(defs: [], lines: Set.new, checks: [])
  return none if places.empty?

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
    names = copied(node.body, locals.writes.filter_map { |name, writes| name if writes.any? { places.include?([_1.line, _1.column]) } })
    names = names.select { locals.reads.key?(_1) }
    next if names.empty?

    defs << node.location.start_line
    names.each { |name| locals.reads.fetch(name).each { lines.merge(_1) } }
  end
  Found.new(defs: defs.sort, lines: lines, checks: [])
end

    # The locals of a body that may hold what a loose local holds: the loose
    # ones, and each one a write gives a value that reads one of them, as
    # `copy = data`. The checker carries the smaller type through the copy
    # too. A name is a name here, whatever block writes it, which can only
    # leave more untyped.
    # @rbs body: Prism::Node
    # @rbs names: Array[Symbol]
    #: (Prism::Node, Array[Symbol]) -> Array[Symbol]
    def self.copied(body, names)
      return names if names.empty?

      writes = [] #: Array[[Symbol, Set[Symbol]]]
      queue = [body] #: Array[Prism::Node]
      while (node = queue.pop)
        next if SCOPES.any? { node.is_a?(_1) }

        queue.concat(node.compact_child_nodes)
        case node
        when Prism::LocalVariableWriteNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode
          name = node.name
          value = node.value
        else next
        end

        read = Set.new #: Set[Symbol]
        inner = [value] #: Array[Prism::Node]
        while (child = inner.pop)
          next if SCOPES.any? { child.is_a?(_1) }

          read << child.name if child.is_a?(Prism::LocalVariableReadNode)
          inner.concat(child.compact_child_nodes)
        end
        writes << [name, read]
      end
      found = names.to_set
      size = -1
      until size == found.size
        size = found.size
        writes.each { |name, read| found << name if read.intersect?(found) }
      end
      found.to_a
    end

    # The local named of the def, with its first write where the shape lets
    # the checker's types of its writes settle what it holds: the first
    # write in the text one the checker follows, and no target among them.
    # A later write the checker follows lands in same, and must hold the
    # first write's type exactly: the checker carries the type of the last
    # followed write into the code it does not follow, so a member there,
    # as `x = nil` after `x = name_or_nil`, would be the narrower type a
    # write in a block escapes.
    # @rbs node: Prism::DefNode
    # @rbs name: Symbol
    # @rbs writes: Array[Write]
    # @rbs lines: Set[Integer]
    # @rbs tested: Set[Symbol]
    #: (Prism::DefNode, Symbol, Array[Write], Set[Integer], Set[Symbol]) -> Check
    def self.check(node, name, writes, lines, tested)
      head, *rest = writes
      first = head if head && !head.again && !head.target && rest.none?(&:target) && !tested.include?(name) && !tested.include?(ANY)
      place = ->(write) { Place.new(line: write.line, column: write.column) } #: ^(Write) -> Place
      Check.new(line: node.location.start_line, last: node.location.end_line, name: name.to_s,
                first: first && place.(first), again: rest.select(&:again).map(&place), same: rest.reject(&:again).map(&place), lines: lines)
    end

    # A call that can write any local of the def where the walk sees no
    # write, as `binding.local_variable_set(:x, 1)` or `eval("x = 1")` does.
    OPENERS = %i[binding eval].freeze #: Array[Symbol]

    # The name tested holds when the body calls one of OPENERS: every local
    # of the def may be written where the walk sees no write.
    ANY = :"*" #: Symbol

    # The locals a condition of the body reads. The checker narrows a local
    # it tests, as `if x.is_a?(Integer)` or `if x`, and keeps the narrowed
    # type past a write it does not follow: with `x = flag ? 1 : "s"`, then
    # `if x.is_a?(Integer)`, then `x = "t"` in a block, it reads Integer
    # where the local holds a String, though the write is at a member of
    # the first write's type. A local read anywhere in a condition is left
    # out, whatever the test, which may leave out a test that narrows
    # nothing; names are not told apart by depth, so a block's own local of
    # the same name leaves it out too.
    # @rbs body: Prism::Node
    #: (Prism::Node) -> Set[Symbol]
    def self.tested(body)
      names = Set.new #: Set[Symbol]
      conditions = [] #: Array[Prism::Node]
      queue = [body] #: Array[Prism::Node]
      while (node = queue.pop)
        next if SCOPES.any? { node.is_a?(_1) }

        case node
        when Prism::IfNode, Prism::UnlessNode, Prism::WhileNode, Prism::UntilNode then conditions << node.predicate
        when Prism::CaseNode, Prism::CaseMatchNode then (predicate = node.predicate) && conditions << predicate
        when Prism::WhenNode then conditions.concat(node.conditions)
        when Prism::AndNode, Prism::OrNode then conditions << node.left << node.right
        when Prism::MatchPredicateNode, Prism::MatchRequiredNode then conditions << node.value
        when Prism::CallNode
          receiver = node.receiver
          conditions << receiver if receiver && (node.safe_navigation? || node.name == :!)
          names << ANY if receiver.nil? && OPENERS.include?(node.name)
        end
        queue.concat(node.compact_child_nodes)
      end
      while (node = conditions.pop)
        next if SCOPES.any? { node.is_a?(_1) }

        names << node.name if node.is_a?(Prism::LocalVariableReadNode)
        conditions.concat(node.compact_child_nodes)
      end
      names
    end

    # The checks that stand: those whose every write the checker typed,
    # each later one at the type of the first write or at one of its
    # members, in a def the checker reports nothing in. Then a later write
    # holds no value the first write's type leaves out, so the type the
    # checker keeps is the local's. A write the checker took as untyped
    # holds what it may, which is how the hole opens.
    # @rbs checks: Array[Check]
    # @rbs writes: Hash[[Integer, Integer], LocalWrite]
    # @rbs reported: Set[Integer]
    #: (Array[Check], Hash[[Integer, Integer], LocalWrite], Set[Integer]) -> Array[Check]
    def self.followed(checks, writes, reported)
      checks.select do |check|
        first = check.first && writes[[check.first.line, check.first.column]]
        next false unless first && first.name == check.name && first.type != "untyped"
        next false if reported.any? { _1.between?(check.line, check.last) }

        members = members(first.type)
        typed = ->(place) { (write = writes[[place.line, place.column]]) && write.name == check.name && write.type != "untyped" ? write : nil } #: ^(Place) -> LocalWrite?
        check.same.all? { (write = typed.(_1)) && write.type == first.type } &&
          check.again.all? { (write = typed.(_1)) && (write.type == first.type || members.include?(write.type)) }
      end
    end

    # The members of a union as the checker prints it, split at the top
    # level only, inside the parentheses Steep puts around a union.
    # @rbs type: String
    #: (String) -> Array[String]
    def self.members(type)
      inner = type[/\A\((.*)\)\z/m, 1]
      return members(inner) if inner && members_closed?(inner)

      parts = [] #: Array[String]
      depth = 0
      current = +""
      type.each_char do |char|
        depth += 1 if "([{".include?(char)
        depth -= 1 if ")]}".include?(char)
        if depth.zero? && char == "|"
          parts << current.strip
          current = +""
        else
          current << char
        end
      end
      parts << current.strip
      parts
    end

    # Whether every bracket the text opens it closes, in order, so that
    # parentheses around it wrap the whole of it.
    # @rbs text: String
    #: (String) -> bool
    def self.members_closed?(text)
      depth = 0
      text.each_char do |char|
        depth += 1 if "([{".include?(char)
        depth -= 1 if ")]}".include?(char)
        return false if depth.negative?
      end
      depth.zero?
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
          start = write.location
          locals.writes[write.name] << Write.new(again: again, line: start.start_line, column: start.start_character_column,
                                                 target: node.is_a?(Prism::LocalVariableTargetNode))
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
        node.compact_child_nodes.each { walk(_1, depth, again || !node.ensure_clause.nil? || (retried && !node.rescue_clause.nil?), retried, locals, around) }
      else
        node.compact_child_nodes.each { walk(_1, depth, again, retried, locals, around) }
      end
    end
  end
end

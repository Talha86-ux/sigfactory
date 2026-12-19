# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require "set"
require_relative "diagnosis"
require_relative "parameters"

module Sigfactory
  # Finds the reads of a record's reader that the checker took as not nil
  # because of a test, where code that runs between the test and the read
  # can change what the reader returns.
  #
  # Rails' readers of a column or of a singular association are marked
  # pure in the signatures, so after `return unless domain` the checker
  # reads `domain` as not nil. It keeps that for the rest of the def: a
  # write such as `self.domain = nil`, a reload, or any other method that
  # changes the record does not end it. This module names those reads, so
  # the narrowing never says more than the code holds.
  #
  # A read is named when the checker reached a pure reader with it, a test
  # of the same reader on the same receiver comes before it, and between
  # that test and the read there is a change of the receiver: a call on it
  # that is not known to change nothing (a writer, reload, update, or
  # save), a new value of its variable, yield, or super. A writer that the
  # caller says changes only some readers, as a column writer of Rails
  # changes its column and the belongs_to keyed by it, is a change of
  # those alone, and a method of the app is a change of what its body can
  # change (Effects). When the read is inside a loop or a block that the
  # test is not in, a change anywhere in that loop or block counts, since
  # it can run before the next read. Where the read is the
  # receiver of a call, it is named only when the checker gave that call a
  # receiver without nil, which says that the test narrowed it. A record
  # that reaches a method as an argument is not followed.
  #
  # It is pure: the app's Ruby texts, the calls the checker found in them,
  # and the methods the signatures declare pure or without effect in; the
  # reads out. It knows Prism, and nothing of Steep or files.
  module ChangedReads
    # The id of the diagnostic sigfactory check prints for a read.
    ID = "Sigfactory::ChangedRead" #: String

    # A read, the test that narrowed it, and the first change between them.
    Read = Data.define(
      :path, #: String
      :line, #: Integer
      :column, #: Integer
      :owner, #: String
      :name, #: String
      :tested, #: Integer
      :changed, #: Integer
      :change #: String
    )

    class Read
      # What sigfactory check prints for the read.
      #: () -> String
      def message
        "#{owner}##{name} can be nil here. It was checked on line #{tested}, but #{change} on line #{changed} can change it."
      end

      # The read as a diagnostic, which the shelf can hold.
      #: () -> Diagnostic
      def diagnostic
        Diagnostic.new(path: path, line: line, column: column, severity: "error", id: ID, message: message,
                       model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil)
      end
    end

    # The methods of Ruby and Rails that change no attribute and no
    # association of a record, by name, for the calls whose declaration
    # the checker did not reach. Kernel's own functions are here too: they
    # run no code of the record.
    READ_ONLY = %i[
      new_record? persisted? destroyed? previously_new_record? errors id changed? changes changed_attributes
      has_changes_to_save? class is_a? kind_of? instance_of? nil? present? blank? presence respond_to?
      frozen? to_s to_param inspect hash == != eql? equal? !
      raise fail format sprintf puts p print lambda proc Integer Float String Array Hash
    ].to_set.freeze #: Set[Symbol]

    # A name a reader can have.
    READER = /\A[a-z_][A-Za-z0-9_]*\z/ #: Regexp

    # The reads in the files. pure holds the declarations of the pure
    # readers, as the checker names them (`::Story::_Record#domain`),
    # read_only the declarations of the methods that change nothing, and
    # writes, for a writer that changes some readers of its receiver and
    # no other, the names of those readers by the writer's declaration
    # (`::Story#domain_id=` to `domain_id` and `domain`).
    # @rbs files: Hash[String, String]
    # @rbs calls: Array[Parameters::Call]
    # @rbs pure: Set[String]
    # @rbs read_only: Set[String]
    # @rbs writes: Hash[String, Set[String]]
    #: (Hash[String, String], Array[Parameters::Call], Set[String], Set[String], ?Hash[String, Set[String]]) -> Array[Read]
    def self.of(files, calls, pure, read_only, writes = {})
      by_place = {} #: Hash[[String, Integer, String], Array[Parameters::Call]]
      calls.each { (by_place[[_1.path, _1.line, _1.name]] ||= []) << _1 }
      effects = Effects.new(files, by_place, pure, read_only, writes)
      files.sort.flat_map do |path, text|
        next [] unless calls.any? { _1.path == path && _1.reached.any? { |reached| pure.include?(reached) } }

        Code.new(path, text, by_place, pure, read_only, writes, effects).reads
      end
    end

    # What a call of the app's own methods can change of its receiver,
    # read from the bodies of those methods. A body changes an instance
    # variable it writes, the readers a column writer it calls on self
    # names, and a reader of self it calls a method on that is not known
    # to change nothing; and through each method of the app it calls on
    # self, what that one changes. Anything it cannot read makes it a
    # change of everything: yield, super, self handed on as a value, a call
    # on self that the checker did not resolve or that reached a library
    # method not known to change nothing (such as send or save), and a
    # method that calls itself again. A call on anything that is not self
    # or a reader of self is not followed, as within one def. A method
    # that another class of the app defines with the same name counts too,
    # since the receiver can be an object of a subclass.
    class Effects
      # Names whose call on self runs code that sigfactory does not read.
      DYNAMIC = %i[send public_send __send__ instance_variable_set instance_eval instance_exec method tap then].to_set.freeze #: Set[Symbol]

      # @rbs @files: Hash[String, String]
      # @rbs @calls: Hash[[String, Integer, String], Array[Parameters::Call]]
      # @rbs @pure: Set[String]
      # @rbs @read_only: Set[String]
      # @rbs @writes: Hash[String, Set[String]]
      # @rbs @declared: Hash[String, String]?
      # @rbs @defs: Hash[String, Array[[String, Prism::DefNode, Set[Symbol]]]]
      # @rbs @memo: Hash[[String, Integer], Set[String]?]

      # @rbs files: Hash[String, String]
      # @rbs calls: Hash[[String, Integer, String], Array[Parameters::Call]]
      # @rbs pure: Set[String]
      # @rbs read_only: Set[String]
      # @rbs writes: Hash[String, Set[String]]
      #: (Hash[String, String], Hash[[String, Integer, String], Array[Parameters::Call]], Set[String], Set[String], Hash[String, Set[String]]) -> void
      def initialize(files, calls, pure, read_only, writes)
        @files = files
        @calls = calls
        @pure = pure
        @read_only = read_only
        @writes = writes
        @declared = nil
        @defs = {}
        @memo = {}
      end

      # The paths of its receiver a call can change, each a reader (`user`,
      # `user.profile`) or an instance variable (`ivar:@cache`), when every
      # declaration the checker reached with it is a method of the app or
      # one known to change nothing or only some readers; nil when the call
      # can change anything.
      # @rbs reached: Array[String]
      #: (Array[String]) -> Set[String]?
      def of(reached)
        return if reached.empty?

        index
        found = Set.new #: Set[String]
        reached.each do |declaration|
          next if @pure.include?(declaration) || @read_only.include?(declaration)

          if (readers = @writes[declaration])
            found.merge(readers)
            next
          end
          name = (@declared || {})[declaration] or return
          (@defs[name] || []).each do |path, definition, readers|
            changed = body(path, definition, readers) or return
            found.merge(changed)
          end
        end
        found
      end

      private

      # The app's instance methods: by declaration, as the checker names
      # it, the method's name; by name, every def of it.
      #: () -> void
      def index
        return if @declared

        declared = {} #: Hash[String, String]
        @files.each do |path, text|
          root = Prism.parse(text).value
          readers = Set.new #: Set[Symbol]
          gather_readers(root, readers)
          collect(root, [], path, readers, declared)
        end
        @declared = declared
      end

      # @rbs node: Prism::Node
      # @rbs nesting: Array[String]
      # @rbs path: String
      # @rbs readers: Set[Symbol]
      # @rbs declared: Hash[String, String]
      #: (Prism::Node, Array[String], String, Set[Symbol], Hash[String, String]) -> void
      def collect(node, nesting, path, readers, declared)
        case node
        when Prism::ClassNode, Prism::ModuleNode
          inner = nesting + [node.constant_path.slice.delete_prefix("::")]
          node.compact_child_nodes.each { collect(_1, inner, path, readers, declared) }
          return
        when Prism::SingletonClassNode then return
        when Prism::DefNode
          return if node.receiver || nesting.empty?

          name = node.name.to_s
          declared["::#{nesting.join("::")}##{name}"] = name
          (@defs[name] ||= []) << [path, node, readers]
          return
        end
        node.compact_child_nodes.each { collect(_1, nesting, path, readers, declared) }
      end

      # The names a file gives to attr_reader or attr_accessor.
      # @rbs node: Prism::Node
      # @rbs readers: Set[Symbol]
      #: (Prism::Node, Set[Symbol]) -> void
      def gather_readers(node, readers)
        if node.is_a?(Prism::CallNode) && node.receiver.nil? && %i[attr_reader attr_accessor].include?(node.name)
          node.arguments&.arguments&.each { readers << Literal.symbol(_1.unescaped) if _1.is_a?(Prism::SymbolNode) }
        end
        node.compact_child_nodes.each { gather_readers(_1, readers) }
      end

      # What one def can change of self, or nil.
      # @rbs path: String
      # @rbs definition: Prism::DefNode
      # @rbs readers: Set[Symbol]
      #: (String, Prism::DefNode, Set[Symbol]) -> Set[String]?
      def body(path, definition, readers)
        key = [path, definition.location.start_offset] #: [String, Integer]
        # A method that reaches itself again is read as a change of
        # everything, rather than followed to a fixed point.
        return @memo[key] if @memo.key?(key)

        @memo[key] = nil
        found = Set.new #: Set[String]
        @memo[key] = walk(definition.body, definition, path, readers, found) ? found : nil
      end

      # Adds what the node and the nodes in it change to found; false when
      # they can change anything.
      # @rbs node: Prism::Node?
      # @rbs parent: Prism::Node
      # @rbs path: String
      # @rbs readers: Set[Symbol]
      # @rbs found: Set[String]
      #: (Prism::Node?, Prism::Node, String, Set[Symbol], Set[String]) -> bool
      def walk(node, parent, path, readers, found)
        return true if node.nil?

        case node
        when Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode then return true
        when Prism::YieldNode, Prism::SuperNode, Prism::ForwardingSuperNode then return false
        when Prism::SelfNode
          return parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node)
        when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableOrWriteNode,
             Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableTargetNode
          found << "ivar:#{node.name}"
        when Prism::CallNode
          return false unless call(node, path, readers, found)
        end
        node.compact_child_nodes.all? { walk(_1, node, path, readers, found) }
      end

      # Adds what a call changes of self; false when it can change anything.
      # @rbs node: Prism::CallNode
      # @rbs path: String
      # @rbs readers: Set[Symbol]
      # @rbs found: Set[String]
      #: (Prism::CallNode, String, Set[Symbol], Set[String]) -> bool
      def call(node, path, readers, found)
        on = self_path(node.receiver) or return true
        return false if on.empty? && DYNAMIC.include?(node.name)
        return true if READ_ONLY.include?(node.name)

        reached = @calls.fetch([path, node.location.start_line, node.name.to_s], []).flat_map(&:reached)
        return true if !reached.empty? && reached.all? { @pure.include?(_1) || @read_only.include?(_1) }

        unless on.empty?
          # A call on a reader of self changes what that reader gives.
          found << on
          return true
        end
        return true if readers.include?(node.name) && node.arguments.nil?

        changed = of(reached) or return false
        found.merge(changed)
        true
      end

      # The reader path of self a receiver is ("" for self itself), or nil
      # when it is not self or a read of a reader of self.
      # @rbs node: Prism::Node?
      #: (Prism::Node?) -> String?
      def self_path(node)
        case node
        when nil, Prism::SelfNode then ""
        when Prism::CallNode
          return unless node.arguments.nil? && node.block.nil? && node.name.to_s.match?(READER)

          inner = self_path(node.receiver) or return
          inner.empty? ? node.name.to_s : "#{inner}.#{node.name}"
        end
      end
    end

    # One file's reads.
    class Code
      # @rbs @path: String
      # @rbs @root: Prism::Node
      # @rbs @calls: Hash[[String, Integer, String], Array[Parameters::Call]]
      # @rbs @pure: Set[String]
      # @rbs @read_only: Set[String]
      # @rbs @writes: Hash[String, Set[String]]
      # @rbs @effects: Effects
      # @rbs @parents: Hash[Prism::Node, Prism::Node]
      # @rbs @readers: Set[Symbol]

      # @rbs path: String
      # @rbs text: String
      # @rbs calls: Hash[[String, Integer, String], Array[Parameters::Call]]
      # @rbs pure: Set[String]
      # @rbs read_only: Set[String]
      # @rbs writes: Hash[String, Set[String]]
      # @rbs effects: Effects
      #: (String, String, Hash[[String, Integer, String], Array[Parameters::Call]], Set[String], Set[String], Hash[String, Set[String]], Effects) -> void
      def initialize(path, text, calls, pure, read_only, writes, effects)
        @path = path
        @root = Prism.parse(text).value
        @calls = calls
        @pure = pure
        @read_only = read_only
        @writes = writes
        @effects = effects
        @parents = {}
        link(@root)
        @readers = attribute_readers
      end

      #: () -> Array[Read]
      def reads
        found = [] #: Array[Read]
        each_def(@root) { found.concat(reads_in(_1)) }
        found
      end

      private

      # @rbs node: Prism::Node
      #: (Prism::Node) -> void
      def link(node)
        node.compact_child_nodes.each do |child|
          @parents[child] = node
          link(child)
        end
      end

      # @rbs node: Prism::Node
      # @rbs &block: (Prism::DefNode) -> void
      #: (Prism::Node) { (Prism::DefNode) -> void } -> void
      def each_def(node, &block)
        yield node if node.is_a?(Prism::DefNode)
        node.compact_child_nodes.each { each_def(_1, &block) }
      end

      # The names the file gives to attr_reader or attr_accessor, and to
      # no def: such a reader returns its variable and changes nothing.
      #: () -> Set[Symbol]
      def attribute_readers
        named = Set.new #: Set[Symbol]
        defined = Set.new #: Set[Symbol]
        gather(@root, named, defined)
        named - defined
      end

      # @rbs node: Prism::Node
      # @rbs named: Set[Symbol]
      # @rbs defined: Set[Symbol]
      #: (Prism::Node, Set[Symbol], Set[Symbol]) -> void
      def gather(node, named, defined)
        case node
        when Prism::DefNode then defined << node.name
        when Prism::CallNode
          if node.receiver.nil? && %i[attr_reader attr_accessor].include?(node.name)
            node.arguments&.arguments&.each { named << Literal.symbol(_1.unescaped) if _1.is_a?(Prism::SymbolNode) }
          end
        end
        node.compact_child_nodes.each { gather(_1, named, defined) }
      end

      # The nodes of a def's body,  outside the defs and classes in it, in
      # the order they start.
      # @rbs node: Prism::Node
      # @rbs found: Array[Prism::Node]
      #: (Prism::Node, ?Array[Prism::Node]) -> Array[Prism::Node]
      def body_nodes(node, found = [])
        node.compact_child_nodes.each do |child|
          next if child.is_a?(Prism::DefNode) || child.is_a?(Prism::ClassNode) || child.is_a?(Prism::ModuleNode) || child.is_a?(Prism::SingletonClassNode)

          found << child
          body_nodes(child, found)
        end
        found
      end

      # @rbs definition: Prism::DefNode
      #: (Prism::DefNode) -> Array[Read]
      def reads_in(definition)
        nodes = body_nodes(definition)
        reads = [] #: Array[[Prism::CallNode, String]]
        nodes.each do |node|
          next unless node.is_a?(Prism::CallNode)

          key = read_key(node)
          reads << [node, key] if key
        end
        reads.filter_map do |pair|
          node, key = pair
          owner = pure_owner(node) or next
          next unless narrowed?(node)

          test = reads.reverse_each.find { |other| other[1] == key && other[0].name == node.name && before?(other[0], node) && tested?(other[0]) }
          next unless test

          tested = test[0]
          change = first_change(nodes, key, tested, node) or next
          location = node.location
          Read.new(path: @path, line: location.start_line, column: (node.message_loc || location).start_column,
                   owner: owner, name: node.name.to_s, tested: tested.location.start_line,
                   changed: change.location.start_line, change: describe(change))
        end
      end

      # The receiver of a read as a key, or nil when the node is not a read
      # of a reader: a call with no argument and no block on self, a
      # local, an instance variable, or another such read.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> String?
      def read_key(node)
        return unless node.arguments.nil? && node.block.nil? && node.name.to_s.match?(READER)

        receiver_key(node.receiver)
      end

      # @rbs node: Prism::Node?
      #: (Prism::Node?) -> String?
      def receiver_key(node)
        case node
        when nil, Prism::SelfNode then "self"
        when Prism::LocalVariableReadNode then "lvar:#{node.name}"
        when Prism::InstanceVariableReadNode then "ivar:#{node.name}"
        when Prism::CallNode
          inner = read_key(node)
          inner && "#{inner}.#{node.name}"
        end
      end

      # The model of the pure reader the checker reached with the read, or
      # nil when it reached none.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> String?
      def pure_owner(node)
        reached = calls_at(node).flat_map(&:reached).find { @pure.include?(_1) } or return
        owner = reached.split("#").first.to_s.delete_prefix("::")
        owner.sub(/::_(Record|Unsaved)\z/, "")
      end

      # Whether the checker read the value as narrowed: where the read is
      # the receiver of a call, that call's receiver has no nil; anywhere
      # else the checker does not say, and the read counts.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> bool
      def narrowed?(node)
        parent = @parents[node]
        return true unless parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node)
        return false if parent.call_operator == "&."

        receivers = calls_at(parent).map(&:receiver_type)
        receivers.empty? || receivers.any? { |type| type && type != "untyped" && !type.include?("nil") && !type.end_with?("?") }
      end

      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> Array[Parameters::Call]
      def calls_at(node) = @calls.fetch([@path, node.location.start_line, node.name.to_s], [])

      # @rbs earlier: Prism::Node
      # @rbs later: Prism::Node
      #: (Prism::Node, Prism::Node) -> bool
      def before?(earlier, later) = earlier.location.end_offset <= later.location.start_offset

      # Whether the read is part of a test: the condition of an if,
      # unless, while, or until, the left side of `&&` or `||`, or what `!`
      # negates.
      # @rbs node: Prism::Node
      #: (Prism::Node) -> bool
      def tested?(node)
        child = node
        while (parent = @parents[child])
          case parent
          when Prism::IfNode, Prism::UnlessNode, Prism::WhileNode, Prism::UntilNode
            return parent.predicate.equal?(child)
          when Prism::AndNode, Prism::OrNode
            return true if parent.left.equal?(child)
          when Prism::CallNode
            return true if parent.name == :! && parent.receiver.equal?(child)
          when Prism::StatementsNode, Prism::DefNode then return false
          end
          child = parent
        end
        false
      end

      # The first change of the receiver between the test and the read,
      # or anywhere in a loop or block that holds the read and not the
      # test.
      # @rbs nodes: Array[Prism::Node]
      # @rbs key: String
      # @rbs test: Prism::Node
      # @rbs read: Prism::Node
      #: (Array[Prism::Node], String, Prism::Node, Prism::Node) -> Prism::Node?
      def first_change(nodes, key, test, read)
        loop_node = loop_around(read, test)
        nodes.find do |node|
          between = before?(test, node) && node.location.start_offset < read.location.start_offset
          within = loop_node && inside?(node, loop_node)
          (between || within) && !inside?(read, node) && !inside?(test, node) && changes?(node, key, read)
        end
      end

      # The outermost loop or block around the read that does not hold the
      # test.
      # @rbs read: Prism::Node
      # @rbs test: Prism::Node
      #: (Prism::Node, Prism::Node) -> Prism::Node?
      def loop_around(read, test)
        found = nil #: Prism::Node?
        node = read
        while (node = @parents[node])
          break if node.is_a?(Prism::DefNode)
          next unless node.is_a?(Prism::WhileNode) || node.is_a?(Prism::UntilNode) || node.is_a?(Prism::ForNode) || node.is_a?(Prism::BlockNode) || node.is_a?(Prism::LambdaNode)

          found = node unless inside?(test, node)
        end
        found
      end

      # @rbs node: Prism::Node
      # @rbs outer: Prism::Node
      #: (Prism::Node, Prism::Node) -> bool
      def inside?(node, outer)
        outer.location.start_offset <= node.location.start_offset && node.location.end_offset <= outer.location.end_offset
      end

      # Whether the node can change what the read gives, whose receiver
      # is the key.
      # @rbs node: Prism::Node
      # @rbs key: String
      # @rbs read: Prism::Node
      #: (Prism::Node, String, Prism::Node) -> bool
      def changes?(node, key, read)
        root = key.split(".").first.to_s
        case node
        when Prism::YieldNode, Prism::SuperNode, Prism::ForwardingSuperNode then true
        when Prism::LocalVariableWriteNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
             Prism::LocalVariableAndWriteNode, Prism::LocalVariableTargetNode
          root == "lvar:#{node.name}"
        when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableOrWriteNode,
             Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableTargetNode
          root == "ivar:#{node.name}"
        when Prism::CallNode
          return false if read_only?(node)

          on = receiver_key(node.receiver)
          return false unless on
          # A writer that changes only some readers changes no instance
          # variable of the program's own and not the receiver itself.
          path = read.is_a?(Prism::CallNode) ? "#{key}.#{read.name}" : key
          if (written = written_readers(node))
            return path.start_with?("#{on}.") && written.include?(path.delete_prefix("#{on}.").split(".").first.to_s)
          end
          # A method of the app changes what its body can change.
          if (changed = @effects.of(calls_at(node).flat_map(&:reached)))
            return changed.any? do |change|
              next on == "self" && root == change if change.start_with?("ivar:")

              path == "#{on}.#{change}" || path.start_with?("#{on}.#{change}.")
            end
          end
          # A method of self can write any instance variable of self.
          return true if on == "self" && root.start_with?("ivar:")

          key == on || key.start_with?("#{on}.")
        else false
        end
      end

      # Whether the call changes nothing of its receiver: a method of Ruby
      # or Rails that changes nothing, or one whose declarations the
      # checker reached are all pure readers or declared without effect.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> bool
      def read_only?(node)
        return true if READ_ONLY.include?(node.name)
        return true if @readers.include?(node.name) && receiver_key(node.receiver) == "self"

        reached = calls_at(node).flat_map(&:reached)
        !reached.empty? && reached.all? { @pure.include?(_1) || @read_only.include?(_1) }
      end

      # The readers of its receiver a call can change, when every
      # declaration the checker reached with it is a writer that changes
      # only those; nil when the call can change any.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> Set[String]?
      def written_readers(node)
        reached = calls_at(node).flat_map(&:reached)
        return if reached.empty?

        names = Set.new #: Set[String]
        reached.each do |declaration|
          readers = @writes[declaration] or return
          names.merge(readers)
        end
        names
      end

      # The change in the words of a line.
      # @rbs node: Prism::Node
      #: (Prism::Node) -> String
      def describe(node)
        case node
        when Prism::YieldNode then "yield"
        when Prism::SuperNode, Prism::ForwardingSuperNode then "super"
        when Prism::CallNode then "the call #{node.name}"
        else "the write #{node.location.slice.lines.first.to_s.strip}"
        end
      end
    end
  end
end

# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require "set"
require_relative "facts"
require_relative "assigned"
require_relative "closed_world"
require_relative "results"

module Sigfactory
  # Finds where every read in a def sees the same write or excludes nil.
  # The class keeps its type across all methods.
  #
  # The checker never narrows an instance variable: after
  # `return unless @user` it still reads `@user` as `User | nil`, and so it
  # does in an action that a before_action guards. A type with nil would
  # then flag every guarded read. A `@type ivar` note in the def tells the
  # checker the type in that def; the note holds for the whole def, so a
  # type must hold at every read, including reads in the parameters.
  #
  # A read is guarded when, on every path to it, a test of the variable
  # has excluded nil (`@x.nil?`, `!@x`, `@x.blank?` and their opposites in
  # an if, unless, `and`, or `or`) with no write of the variable and no
  # call on self that can write it since. A def starts guarded when it is
  # an action and every before_action that each controller runs for it
  # with a method ends guarded on each path that reaches the action, at
  # least one without a condition; or when it is private or protected,
  # or public with every call the caller can see (seen), no symbol names
  # it, and the class calls it only where the variable is guarded. A
  # write starts a guard only where the checker typed its value without
  # nil (written): another value can be nil. A read that
  # only tests the variable (`nil?`, `!`, `&.`, a condition) is fine
  # either way and needs no guard.
  #
  # It is pure: the app's Ruby texts, the facts' controllers, and the
  # types of the variables in; the notes out. It knows Prism, and nothing
  # of Steep or files.
  module Guarded
    # A note for the checker: at the end of a line of a def, the variable
    # of the class and its type without nil.
    Note = Data.define(
      :path, #: String
      :line, #: Integer
      :owner, #: String
      :name, #: String
      :type #: String
    )

    # The calls on a variable that nil answers too, so a read that makes
    # one needs no guard.
    TESTS = %i[nil? blank? present? presence ! is_a? instance_of? kind_of? respond_to?].to_set.freeze #: Set[Symbol]

    # A test that is true when the variable holds no value.
    EMPTY = %i[nil? blank?].to_set.freeze #: Set[Symbol]

    # A test that is true when the variable holds a value.
    HELD = %i[present? presence].to_set.freeze #: Set[Symbol]

    # Calls on self that reach a method by the name in their first argument.
    BY_NAME = [*ClosedWorld::SENDS, *ClosedWorld::METHOD_OBJECTS].to_set.freeze #: Set[Symbol]

    # The notes for the variables, each given as its owner, its name with
    # the @, and the type of it the signatures write. taken holds, by
    # path, the lines that have a note already. seen holds the public
    # methods, by owner and name, that no call the caller cannot see may
    # reach: each call of one is a call on self that the walk reads.
    # written holds the writes, by path, line, and name, whose value the
    # checker typed without nil. writes holds the values themselves, so
    # a def can exclude types written only in another action.
    # @rbs files: Hash[String, String]
    # @rbs controllers: Array[Facts::Controller]
    # @rbs variables: Array[[String, String, String]]
    # @rbs writes: Array[Results::Assignment]
    # @rbs taken: Hash[String, Set[Integer]]
    # @rbs seen: Set[[String, Symbol]]
    # @rbs written: Set[[String, Integer, String]]
    #: (Hash[String, String], Array[Facts::Controller], Array[[String, String, String]], ?taken: Hash[String, Set[Integer]], ?seen: Set[[String, Symbol]], ?written: Set[[String, Integer, String]], ?writes: Array[Results::Assignment]) -> Array[Note]
    def self.notes(files, controllers, variables, taken: {}, seen: Set.new, written: Set.new, writes: [])
      code = Assigned::Code.new(files)
      modules = module_defs(files)
      used = taken.transform_values(&:dup)
      groups = writes.group_by { [_1.owner.to_s, _1.name] }
      variables.sort.flat_map do |owner, name, type|
        held = held(type)
        next [] unless code.classes.key?(owner)

        walk = Walk.new(code, modules, controllers, owner, name.to_sym, seen:, written:)
        choices = walk.narrower(type, groups.fetch([owner, name], [])).to_h
        walk.guarded.each { |found| choices[found] ||= held } if held
        choices.filter_map do |found, chosen|
          place = place(found, files.fetch(found.path, ""), used[found.path] ||= Set.new) or next
          Note.new(path: found.path, line: place, owner: owner, name: name, type: chosen)
        end
      end
    end

    # The defs of the app's modules, by name: a class that includes a
    # module runs them as its own, so a call on self that no class
    # defines may reach one.
    # @rbs files: Hash[String, String]
    #: (Hash[String, String]) -> Hash[Symbol, Array[Prism::DefNode]]
    def self.module_defs(files)
      found = Hash.new { |hash, name| hash[name] = [] } #: Hash[Symbol, Array[Prism::DefNode]]
      files.each_value do |text|
        pending = [[Prism.parse(text).value, false]] #: Array[[Prism::Node, bool]]
        until pending.empty?
          pair = pending.pop or break
          node, in_class = pair
          case node
          when Prism::ClassNode, Prism::SingletonClassNode then in_class = true
          when Prism::ModuleNode then in_class = false
          when Prism::DefNode
            found[node.name] << node if !in_class && node.receiver.nil?
            next
          end
          node.compact_child_nodes.each { pending << [_1, in_class] }
        end
      end
      found
    end

    # The type without nil, or nil when nil is all it holds or it holds
    # no nil.
    # @rbs type: String
    #: (String) -> String?
    def self.held(type)
      arms = Results.arms(type)
      return nil unless arms.include?("nil")

      left = arms - ["nil"]
      left.empty? ? nil : Results.union(left)
    end

    # The line of the def that takes the note: the def's own line, else
    # the last line of a statement of its body that nothing follows. The
    # note then moves no line and no column, and the checker reads it as
    # the def's: a note inside an if or a block would hold only there.
    # @rbs found: Assigned::Def
    # @rbs text: String
    # @rbs used: Set[Integer]
    #: (Assigned::Def, String, Set[Integer]) -> Integer?
    def self.place(found, text, used)
      node = found.node
      return nil if node.equal_loc

      lines = text.lines
      header = node.rparen_loc || node.name_loc
      candidates = [header.end_line]
      # A rescue on the method wraps its statements in an implicit begin.
      # The first statement can still hold a second note for this def.
      body = statements(node)
      if body
        body.body.each { candidates << _1.location.end_line unless heredoc?(_1) }
      end
      line = candidates.find do |at|
        next false if used.include?(at)

        offset = at == header.end_line ? header.end_column : last_column(node, at)
        rest = lines[at - 1].to_s.byteslice(offset..).to_s
        offset && rest.strip.empty?
      end
      used << line if line
      line
    end

    # The column where the statement that ends on the line ends.
    # @rbs node: Prism::DefNode
    # @rbs line: Integer
    #: (Prism::DefNode, Integer) -> Integer
    def self.last_column(node, line)
      statements(node)&.body&.reverse&.find { _1.location.end_line == line }&.location&.end_column || 0
    end

    #: (Prism::DefNode) -> Prism::StatementsNode?
    def self.statements(node)
      body = node.body
      return body if body.is_a?(Prism::StatementsNode)

      body.statements if body.is_a?(Prism::BeginNode) && !body.begin_keyword_loc
    end

    # Whether the statement holds a heredoc, whose text runs on past the
    # line its opening is on.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.heredoc?(node)
      pending = [node] #: Array[Prism::Node]
      until pending.empty?
        child = pending.pop or break
        case child
        when Prism::StringNode, Prism::InterpolatedStringNode, Prism::XStringNode, Prism::InterpolatedXStringNode
          return true if child.opening_loc&.slice&.start_with?("<<")
        end

        pending.concat(child.compact_child_nodes)
      end
      false
    end

    # The defs of one variable of one class and its subclasses, and which
    # of them read it only where it is guarded.
    class Walk
      # @rbs @code: Assigned::Code
      # @rbs @modules: Hash[Symbol, Array[Prism::DefNode]]
      # @rbs @controllers: Array[Facts::Controller]
      # @rbs @owner: String
      # @rbs @name: Symbol
      # @rbs @calls: Hash[[String, Symbol], Array[bool]]
      # @rbs @ends: Hash[[String, Symbol], bool]
      # @rbs @writers: Hash[[String, Symbol], bool]
      # @rbs @seen: Set[[String, Symbol]]
      # @rbs @written: Set[[String, Integer, String]]

      #: (Assigned::Code, Hash[Symbol, Array[Prism::DefNode]], Array[Facts::Controller], String, Symbol, ?seen: Set[[String, Symbol]], ?written: Set[[String, Integer, String]]) -> void
      def initialize(code, modules, controllers, owner, name, seen: Set.new, written: Set.new)
        @code = code
        @modules = modules
        @controllers = controllers
        @owner = owner
        @name = name
        @calls = Hash.new { |hash, at| hash[at] = [] }
        @ends = {}
        @writers = {}
        @seen = seen
        @written = written
      end

      # The defs that read the variable where it needs a value, each read
      # guarded.
      #: () -> Array[Assigned::Def]
      def guarded
        defs = @code.family(@owner).flat_map { |klass| @code.classes.fetch(klass).defs.map { |name, found| [klass, name, found] } } #: Array[[String, Symbol, Assigned::Def]]
        entries = settle(defs)
        defs.filter_map do |klass, name, found|
          walk = Path.new(self, klass, @name, found.path, halts: false)
          walk.run(found.node.body, entries.fetch([klass, name]))
          found if walk.needed.positive? && walk.bare.empty?
        end
      end

      # A note covers a whole def. A direct write must precede every
      # read, with no other write or call that can change it afterwards.
      # A callback may supply the write only for the actions it reaches.
      #: (String, Array[Results::Assignment]) -> Array[[Assigned::Def, String]]
      def narrower(type, writes)
        return [] if writes.empty? || Results.arms(type).size < 2

        @code.classes.fetch(@owner).defs.filter_map do |method, found|
          node = found.node
          body = node.body
          next unless body.is_a?(Prism::StatementsNode)
          next if node.parameters && Assigned::Code.reads(node.parameters).any? { _1.name == @name }

          index = body.body.rindex { _1.is_a?(Prism::InstanceVariableWriteNode) && _1.name == @name }
          if index
            next if body.body.take(index + 1).any? { |part| mentions_read?(part) }

            chosen = written_type(found, body.body.fetch(index), writes)
            rest = body.body.drop(index + 1)
          else
            next unless mentions_read?(body)

            chosen = action_type(method, found, writes)
            rest = body.body
          end
          next unless chosen && Results.arms(chosen).to_set.proper_subset?(Results.arms(type).to_set)
          next unless rest.any? { mentions_read?(_1) } && rest.none? { clears?(@owner, _1) }

          [found, chosen]
        end
      end

      #: (Prism::Node) -> bool
      def mentions_read?(node)
        return true if node.is_a?(Prism::InstanceVariableReadNode) && node.name == @name
        return true if node.is_a?(Prism::InstanceVariableOrWriteNode) || node.is_a?(Prism::InstanceVariableAndWriteNode) ||
          node.is_a?(Prism::InstanceVariableOperatorWriteNode)

        node.compact_child_nodes.any? { mentions_read?(_1) }
      end

      #: (Assigned::Def, Prism::Node, Array[Results::Assignment]) -> String?
      def written_type(found, statement, writes)
        matching = writes.select do |write|
          write.path == found.path && write.line == statement.location.start_line && !write.singleton &&
            write.within == found.node.name.to_s
        end
        return unless matching.one?

        value = matching.fetch(0).type
        # A parenthesized result from the checker can look like a method
        # signature in an ivar note. Write the same arms as the class does.
        Results.union([value]) unless Results.unwritten(value)
      end

      #: (Symbol, Assigned::Def, Array[Results::Assignment]) -> String?
      def action_type(method, found, writes)
        place = Facts::Place.new(path: found.path, line: found.node.location.start_line)
        hosts = @controllers.select { _1.actions.include?(method.to_s) && _1.defined[method.to_s] == place }
        return if hosts.empty?

        types = hosts.map { callback_type(_1, method.to_s, writes) }
        types.first if types.uniq.size == 1
      end

      # Walk backwards to the last effective writer. A later conditional
      # writer can replace an earlier value on just one path.
      #: (Facts::Controller, String, Array[Results::Assignment]) -> String?
      def callback_type(host, action, writes)
        host.callbacks.reverse_each do |callback|
          next if (only = callback.only) && !only.include?(action)
          next if callback.except.include?(action)

          method = callback.method or return nil
          key = method.to_sym
          next unless writes?(host.name, key)
          return nil if callback.conditional

          pair = @code.find(host.name, key) or return nil
          owner, found = pair
          return nil unless owner == @owner && host.defined[method] == Facts::Place.new(path: found.path, line: found.node.location.start_line)

          body = found.node.body
          return nil unless body.is_a?(Prism::StatementsNode) && body.body.one?

          write = body.body.fetch(0)
          return nil unless write.is_a?(Prism::InstanceVariableWriteNode) && write.name == @name

          return written_type(found, write, writes)
        end
        nil
      end

      # Whether a call on self from the class can write the variable: the
      # def it reaches in the class or in a module of the app clears the
      # guard, or it is the writer attr_writer makes. A name no text of
      # the app defines is a library's, and a library writes no variable
      # that the app names but through instance_variable_set, which clears
      # wherever it is called on self.
      #: (String, Symbol) -> bool
      def writes?(klass, name)
        key = [klass, name] #: [String, Symbol]
        return @writers.fetch(key) if @writers.key?(key)

        @writers[key] = true
        found = @code.find(klass, name)
        nodes = found ? [found.last.node] : @modules.fetch(name, [])
        @writers[key] = nodes.empty? ? name.to_s == "#{@name.to_s.delete_prefix("@")}=" : nodes.any? { clears?(klass, _1) }
      end

      # Whether running the node can leave the variable with another
      # value: it writes it, yields or calls a block (which may write it
      # through self), calls super, or makes a call on self that can.
      #: (String, Prism::Node) -> bool
      def clears?(klass, node)
        return true if Assigned::Code.writes(node).include?(@name)

        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          case child
          when Prism::YieldNode, Prism::SuperNode, Prism::ForwardingSuperNode then return true
          when Prism::CallNode then return true if clearing?(klass, child)
          end
          pending.concat(child.compact_child_nodes)
        end
        false
      end

      # Whether the call alone can write the variable: a call of a block
      # held in a local, self handed to any call, instance_variable_set,
      # binding, a string run as Ruby, a block held elsewhere run with self,
      # a send or a method object of a name the text does not give on self
      # (the lists of ClosedWorld), or a call on self that can write it. A
      # call on another receiver that is not handed self cannot.
      #: (String, Prism::CallNode) -> bool
      def clearing?(klass, node)
        receiver = node.receiver
        return true if node.name == :call && receiver.is_a?(Prism::LocalVariableReadNode)
        return true if node.arguments&.arguments&.any?(Prism::SelfNode)
        return false unless receiver.nil? || receiver.is_a?(Prism::SelfNode)
        return true if node.name == :instance_variable_set || node.name == :binding
        return true if ClosedWorld::STRING_EVALS.include?(node.name) && node.arguments
        return true if ClosedWorld::BODIES.include?(node.name) && node.block.is_a?(Prism::BlockArgumentNode)
        return writes?(klass, node.name) unless BY_NAME.include?(node.name)

        first = node.arguments&.arguments&.first
        case first
        when Prism::SymbolNode, Prism::StringNode then writes?(klass, Literal.symbol(first.unescaped))
        else true
        end
      end

      #: (Symbol, bool) -> bool
      def ends?(name, halts) = @code.ends?(name, halts)

      # The def a call on self reaches, by where it is written.
      #: (String, Symbol) -> [String, Symbol]?
      def target(klass, name)
        found = @code.find(klass, name) or return nil
        [found.first, name]
      end

      # Whether the write at the line of the file gives the variable a
      # value the checker typed without nil.
      #: (String, Integer) -> bool
      def holds?(path, line) = @written.include?([path, line, @name.to_s])

      # A call site of a def, with whether the variable is guarded there.
      #: ([String, Symbol], bool) -> void
      def called(key, guarded) = @calls[key] << guarded

      private

      # Whether each def starts guarded, read again until nothing changes:
      # a written start never makes a call less guarded.
      #: (Array[[String, Symbol, Assigned::Def]]) -> Hash[[String, Symbol], bool]
      def settle(defs)
        entries = defs.to_h { |klass, name, found| [[klass, name], found.visibility == :public && action?(klass, name, found)] } #: Hash[[String, Symbol], bool]
        loop do
          @calls = Hash.new { |hash, at| hash[at] = [] }
          defs.each { |klass, name, found| Path.new(self, klass, @name, found.path, halts: false).run(found.node.body, entries.fetch([klass, name])) }
          calls = @calls
          changed = false
          defs.each do |klass, name, found|
            next if (found.visibility == :public && !@seen.include?([klass, name])) || named?(name)

            sites = calls.fetch([klass, name], [])
            now = !sites.empty? && sites.all?
            changed ||= now != entries[[klass, name]]
            entries[[klass, name]] = now
          end
          return entries unless changed
        end
      end

      # An action that each controller running it reaches only through
      # before_actions that leave the variable guarded.
      #: (String, Symbol, Assigned::Def) -> bool
      def action?(klass, name, found)
        place = Facts::Place.new(path: found.path, line: found.node.location.start_line)
        running = @controllers.select { _1.actions.include?(name.to_s) && _1.defined[name.to_s] == place }
        !running.empty? && running.all? { guards?(_1, name.to_s) }
      end

      # Whether the before_actions that run for the action leave the
      # variable guarded: each one that can write it ends guarded, and one
      # without a condition does. A block callback may write it, and the
      # text of a block is not read here.
      #: (Facts::Controller, String) -> bool
      def guards?(controller, action)
        running = controller.callbacks.select do |callback|
          next false if (only = callback.only) && !only.include?(action)

          !callback.except.include?(action)
        end
        return false if running.any? { _1.method.nil? }

        guarding = running.select { ends_guarded?(controller.name, _1.method.to_s.to_sym) }
        writing = running.select { writes?(controller.name, _1.method.to_s.to_sym) }
        guarding.any? { !_1.conditional } && writing.all? { guarding.include?(_1) }
      end

      # Whether the def a callback names ends with the variable guarded on
      # each path that goes on to the action.
      #: (String, Symbol) -> bool
      def ends_guarded?(klass, name)
        key = [klass, name] #: [String, Symbol]
        return @ends.fetch(key) if @ends.key?(key)

        @ends[key] = false
        found = @code.find(klass, name) or return false
        @ends[key] = Path.new(self, klass, @name, found.last.path, halts: true).run(found.last.node.body, false) != false
      end

      #: (Symbol) -> bool
      def named?(name) = @code.family(@owner).any? { @code.classes.fetch(_1).named.include?(name) }
    end

    # One walk of a def's body in the order Ruby runs it, with whether the
    # variable is guarded: true, false, or :gone where the path has ended.
    class Path
      # @rbs!
      #   type state = bool | :gone

      # The reads that need a value and are not guarded.
      attr_reader :bare #: Array[Prism::Location]

      # How many reads need a value.
      attr_reader :needed #: Integer

      # @rbs @walk: Walk
      # @rbs @klass: String
      # @rbs @name: Symbol
      # @rbs @returns: state
      # @rbs @halts: bool
      # @rbs @path: String

      #: (Walk, String, Symbol, String, halts: bool) -> void
      def initialize(walk, klass, name, path, halts:)
        @walk = walk
        @klass = klass
        @path = path
        @name = name
        @halts = halts
        @returns = :gone
        @bare = []
        @needed = 0
      end

      #: (Prism::Node?, bool) -> state
      def run(node, guarded)
        after = step(node, guarded)
        @halts ? meet(after, @returns) : after
      end

      private

      #: (state, state) -> state
      def meet(left, right)
        return right if left == :gone
        return left if right == :gone

        left && right
      end

      # The state after a part that may not run, or may run more than
      # once: a write there, or a call that can write, ends the guard.
      #: (Prism::Node?, state) -> state
      def maybe(node, state)
        return state if node.nil? || state == :gone

        step(node, state)
        writes?(node) ? false : state
      end

      #: (Prism::Node) -> bool
      def writes?(node) = @walk.clears?(@klass, node)

      #: (Prism::Node?) -> bool
      def ours?(node) = node.is_a?(Prism::InstanceVariableReadNode) && node.name == @name

      # What a condition says of the variable: :held when it is true only
      # when the variable holds a value, :empty when it is true only when
      # it holds none, nil when it says neither.
      #: (Prism::Node?) -> Symbol?
      def test(node)
        node = inner(node)
        return :held if ours?(node)
        # `if (@x = find)` is true only when the value written is one.
        return :held if node.is_a?(Prism::InstanceVariableWriteNode) && node.name == @name
        return nil unless node.is_a?(Prism::CallNode)

        if node.name == :! && node.arguments.nil?
          inner = test(node.receiver)
          return { held: :empty, empty: :held }[inner] if inner
        end
        return nil unless ours?(node.receiver) && node.arguments.nil?
        return :empty if EMPTY.include?(node.name)

        HELD.include?(node.name) ? :held : nil
      end

      #: (Prism::Node?) -> Prism::Node?
      def inner(node)
        return node unless node.is_a?(Prism::ParenthesesNode) && node.body.is_a?(Prism::StatementsNode) && node.body.body.size == 1

        node.body.body.last
      end

      #: (Prism::Node?) -> Prism::Node?
      def negated(node)
        return node unless node.is_a?(Prism::CallNode) && node.name == :! && node.arguments.nil?

        negated(inner(node.receiver))
      end

      # Steps a condition that test reads: only the value of a write in it
      # runs code; the test itself reads the variable as guarded.
      #: (Prism::Node?, state) -> state
      def tested(node, state)
        found = negated(inner(node))
        found.is_a?(Prism::InstanceVariableWriteNode) ? step(found.value, state) : state
      end

      # The next operand of && runs only on the true path. Joining
      # earlier would lose the guard in a chain of three operands.
      #: (Prism::Node, state) -> [state, state]
      def paths(node, state)
        return [:gone, :gone] if state == :gone

        part = inner(node)
        case part
        when Prism::AndNode
          held, skipped = paths(part.left, state)
          yes, no = paths(part.right, held)
          [yes, meet(skipped, no)]
        when Prism::OrNode
          skipped, empty = paths(part.left, state)
          yes, no = paths(part.right, empty)
          [meet(skipped, yes), no]
        else
          said = test(node)
          at = said ? tested(node, state) : step(node, state)
          return [:gone, :gone] if at == :gone

          # Testing an assignment replaces even a previously held value.
          at = false if negated(part).is_a?(Prism::InstanceVariableWriteNode) && said
          [at || said == :held, at || said == :empty]
        end
      end

      #: (Prism::Node, state, Prism::Node?, Prism::Node?) -> state
      def branch(predicate, state, yes, no)
        truthy, falsey = paths(predicate, state)
        meet(step(yes, truthy), step(no, falsey))
      end

      #: (Prism::Node?, state) -> state
      def step(node, state)
        return state if state == :gone || node.nil?

        case node
        when Prism::InstanceVariableReadNode
          read(node, state)
          state
        when Prism::InstanceVariableWriteNode
          after = step(node.value, state)
          after == :gone || node.name != @name ? after : @walk.holds?(@path, node.location.start_line)
        when Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode
          after = step(node.value, state)
          after == :gone || node.name != @name ? after : false
        when Prism::MultiWriteNode
          after = step(node.value, state)
          targets = [*node.lefts, node.rest, *node.rights].compact
          after != :gone && targets.any? { _1.is_a?(Prism::InstanceVariableTargetNode) && _1.name == @name } ? false : after
        when Prism::StatementsNode
          node.body.inject(state) { |at, child| step(child, at) }
        when Prism::ParenthesesNode then step(node.body, state)
        when Prism::BeginNode
          body = step(node.else_clause, step(node.statements, state))
          rescued = rescues(node.rescue_clause, state == true && !writes?(node))
          ensured = maybe(node.ensure_clause&.statements, state)
          ensured == :gone ? :gone : meet(body, rescued)
        when Prism::RescueModifierNode then meet(step(node.expression, state), step(node.rescue_expression, false))
        when Prism::IfNode then branch(node.predicate, state, node.statements, node.subsequent)
        when Prism::UnlessNode then branch(node.predicate, state, node.else_clause, node.statements)
        when Prism::ElseNode then step(node.statements, state)
        when Prism::CaseNode, Prism::CaseMatchNode
          at = step(node.predicate, state)
          branches = node.conditions.map do |branch|
            case branch
            when Prism::WhenNode then step(branch.statements, branch.conditions.inject(at) { |each, condition| step(condition, each) })
            else step(branch.statements, step(branch.pattern, at))
            end
          end #: Array[state]
          branches.inject(node.else_clause ? step(node.else_clause, at) : at) { |left, right| meet(left, right) }
        when Prism::WhileNode, Prism::UntilNode
          at = step(node.predicate, state)
          maybe(node.statements, at)
        when Prism::AndNode, Prism::OrNode
          truthy, falsey = paths(node, state)
          meet(truthy, falsey)
        when Prism::ReturnNode, Prism::BreakNode, Prism::NextNode
          # Returning from a callback gives control back to the action.
          # Only a halt such as a redirect ends the request.
          after = step(node.arguments, state)
          @returns = meet(@returns, after) if @halts && node.is_a?(Prism::ReturnNode)
          :gone
        when Prism::BlockNode, Prism::LambdaNode then maybe(node.body, state)
        when Prism::DefNode then state
        when Prism::YieldNode, Prism::SuperNode, Prism::ForwardingSuperNode
          after = node.compact_child_nodes.inject(state) { |at, child| step(child, at) }
          after == :gone ? after : false
        when Prism::CallNode then call(node, state)
        else node.compact_child_nodes.inject(state) { |at, child| step(child, at) }
        end
      end

      # A read of the variable: one that only tests it needs no value.
      #: (Prism::InstanceVariableReadNode, state) -> void
      def read(node, state)
        return unless node.name == @name

        @needed += 1
        @bare << node.location unless state == true
      end

      #: (Prism::RescueNode?, state) -> state
      def rescues(clause, state)
        return :gone unless clause

        meet(step(clause.statements, state), rescues(clause.subsequent, state))
      end

      #: (Prism::CallNode, state) -> state
      def call(node, state)
        receiver = node.receiver
        at = if ours?(receiver) && (TESTS.include?(node.name) || node.safe_navigation?)
               state
             else
               step(receiver, state)
             end
        at = step(node.arguments, at)
        block = node.block
        at = maybe(block, at) if block
        return at if at == :gone

        on_self = receiver.nil? || receiver.is_a?(Prism::SelfNode)
        return :gone if receiver.nil? && @walk.ends?(node.name, @halts)

        key = on_self ? @walk.target(@klass, node.name) : nil
        @walk.called(key, at == true) if key
        @walk.clearing?(@klass, node) ? false : at
      end
    end
  end
end

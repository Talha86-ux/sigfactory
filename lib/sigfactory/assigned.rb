# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require "set"
require_relative "facts"
require_relative "receivers"
require_relative "closed_world"

module Sigfactory
  # Decides, for each instance variable that a class of the app writes in
  # its methods, whether every read of it in the app's code is reached
  # only after a write. Such a variable needs no nil in its type; any
  # other keeps nil, since a read can find it unset.
  #
  # A read is settled when one of these holds for the def that holds it:
  # a write comes before it on every path of the def; the def is an
  # action and every controller that runs it has a before_action that
  # writes the variable on every path that goes on to the action; the def
  # is private or protected and the class calls it only where the
  # variable is written; or initialize writes the variable. A callback
  # that renders, redirects, or raises stops the chain, so its path does
  # not reach the action. Rails resolves only: and except: to action
  # names, so the facts give each callback's actions, in the order the
  # chain runs them.
  #
  # Anything the text does not settle counts as a read before a write:
  # a read in a module, in the class body, in a public method that is no
  # action, in a method that a symbol names (a callback, helper_method,
  # send), or in a callback that is a block or has another condition.
  #
  # It is pure: the app's Ruby texts and the facts' controllers in, a
  # verdict for each variable out. It knows Prism and the facts, and
  # nothing of Steep or files.
  module Assigned
    # A variable that a class writes, and when its reads are not all
    # settled, the first one that is not and why.
    Variable = Data.define(
      :owner, #: String
      :name, #: String
      :path, #: String?
      :line, #: Integer?
      :reason #: String?
    )

    class Variable
      #: () -> bool
      def settled? = reason.nil?
    end

    # The calls that end a path of the def they are in.
    ENDS = %i[raise fail].to_set.freeze #: Set[Symbol]

    # The calls that end a before_action's path to the action: the chain
    # stops once the controller has performed or raised.
    HALTS = (ENDS | %i[render redirect_to redirect_back redirect_back_or_to head]).freeze #: Set[Symbol]

    # @rbs files: Hash[String, String]
    # @rbs controllers: Array[Facts::Controller]
    # @rbs plain: bool
    # @rbs models: Array[String]
    #: (Hash[String, String], Array[Facts::Controller], ?plain: bool, ?models: Array[String]) -> Array[Variable]
    def self.variables(files, controllers, plain: false, models: [])
      code = Code.new(files)
      code.classes.keys.sort.flat_map do |owner|
        code.written(owner).sort.map { |name| Verdict.new(code, controllers, owner, name).variable(plain, models.to_set) }
      end
    end

    # A module alone has no one receiver. The booted controller gives
    # both the effective callback chain and the def reached by a symbol.
    # Keep the source of the write so a missing checker answer cannot
    # silently turn another writer into the callback's answer.
    Concern = Data.define(
      :owner, #: String
      :name, #: String
      :source, #: String
      :method_name, #: String
      :path, #: String
      :line, #: Integer
      :reason #: String?
    )

    # @rbs code: Code
    # @rbs controllers: Array[Facts::Controller]
    # @rbs hierarchy: Receivers::Hierarchy
    #: (Code, Array[Facts::Controller], Receivers::Hierarchy) -> Array[Concern]
    def self.concerns(code, controllers, hierarchy)
      methods = {} #: Hash[[String, Facts::Place], [String, Def]]
      code.modules.each do |source, body|
        body.defs.each do |name, found|
          place = Facts::Place.new(path: found.path, line: found.node.location.start_line)
          methods[[name.to_s, place]] = [source, found]
        end
      end
      rows = [] #: Array[Concern]
      controllers.each do |controller|
        next if controller.actions.empty?

        owner = controller.name
        family = Receivers.descendants(hierarchy, owner.delete_prefix("::")).map { "::#{_1}" }
        running = controllers.select { _1.name == owner || family.include?(_1.name) }
        controller.callbacks.each do |callback|
          method = callback.method or next
          place = controller.defined[method] or next
          pair = methods[[method, place]] or next
          source, found = pair
          Code.writes(found.node).uniq.each do |name|
            # A direct first write cannot be passed over by an early return.
            body = found.node.body
            first = body.is_a?(Prism::StatementsNode) ? body.body.first : nil
            direct = first.is_a?(Prism::InstanceVariableWriteNode) && first.name == name
            reached = running.all? do |host|
              host.defined[method] == place && first && code.clear_expression?(first, host, name, Set.new) &&
                host.actions.all? { |action| code.before_read?(host, action, method, name) }
            end
            reason = unless direct && reached
                       "a read of #{name} can come before #{source}##{method} writes it, so sigfactory leaves it untyped"
                     end
            rows << Concern.new(owner:, name: name.to_s, source:, method_name: method, path: found.path,
              line: first ? first.location.start_line : place.line, reason:)
          end
        end
      end
      rows.uniq
    end

    # A def of a class body: its node, file, and visibility.
    Def = Data.define(
      :node, #: Prism::DefNode
      :path, #: String
      :visibility #: Symbol
    )

    # What a class body says, merged over the bodies that reopen it.
    class Body
      attr_reader :defs #: Hash[Symbol, Def]
      attr_reader :named #: Set[Symbol]
      attr_reader :loose #: Array[[String, Prism::InstanceVariableReadNode]]
      attr_accessor :superclass #: String?

      #: () -> void
      def initialize
        @defs = {}
        @named = Set.new
        @loose = []
        @superclass = nil
      end
    end

    # The classes the texts define, by absolute name, and the variables
    # that modules read.
    class Code
      attr_reader :classes #: Hash[String, Body]
      attr_reader :modules #: Hash[String, Body]
      attr_reader :module_reads #: Set[Symbol]

      # @rbs @written: Hash[String, Set[Symbol]]
      # @rbs @defined: Set[Symbol]
      # @rbs @allocations: Set[String?]
      # @rbs @readers: Hash[String?, Set[Symbol]]
      # @rbs @fetched: Set[Symbol]
      # @rbs @fetches_any: bool
      # @rbs @files: Hash[String, String]
      # @rbs @definitions: Array[Redefined::Definition]?
      # @rbs @loud: bool
      # @rbs @opened: Set[String]
      # @rbs @hooked: Set[String]
      # @rbs @mixes: Hash[String, Array[Prism::Node]]

      # @rbs files: Hash[String, String]
      #: (Hash[String, String]) -> void
      def initialize(files)
        @classes = {}
        @modules = {}
        @module_reads = Set.new
        @allocations = Set.new
        @readers = {}
        @fetched = Set.new
        @fetches_any = false
        @loud = false
        @opened = Set.new
        @hooked = Set.new
        @mixes = {}
        trees = [] #: Array[Prism::Node]
        files.sort.each do |path, text|
          result = Prism.parse(text)
          tree = result.value
          trees << tree
          @loud ||= !result.success?
          visit(tree, [], path, nil)
          fetches(tree)
          allocations(tree, nil)
        end
        # The modules whose own body defines a hook that runs when they are
        # mixed in, read before any mixin of them is judged.
        trees.each { |tree| modules_of(tree, nil) }
        trees.each { |tree| opens(tree, nil, nil) }
        @written = {} #: Hash[String, Set[Symbol]]
        @defined = files.values.flat_map { Code.defined_names(Prism.parse(_1).value) }.to_set
        @files = files
      end

      # Whether a call of the name with no receiver ends the path. raise and
      # fail end it, and render and the redirects end a before_action's,
      # only as the library defines them: a definition of the name anywhere in
      # the app's texts, by any way ClosedWorld reads, may be the one the
      # call reaches, and it may return.
      #: (Symbol, bool) -> bool
      def ends?(name, halts) = (halts ? HALTS : ENDS).include?(name) && !may_define?(name)

      # Whether a text of the app defines a method of the name anywhere, or
      # defines one under a name the text does not spell.
      #: (Symbol) -> bool
      def defines?(name) = @defined.include?(name) || @defined.include?(UNKNOWN)

      # Whether any definition of the texts, on any owner, by any way
      # ClosedWorld reads (a def, an alias, a definer, a send of one, a
      # string of code), may give a method the name.
      #: (Symbol) -> bool
      def may_define?(name)
        return true if defines?(name)

        definitions = (@definitions ||= Redefined.definitions(@files))
        ClosedWorld.may_define?(@files, name.to_s, definitions:)
      end

      # What defined_names gives for a method defined under a name the text
      # does not spell, which may be any name.
      UNKNOWN = :"(a name the text does not spell)" #: Symbol

      # The calls that define a method under the name of their first
      # argument, and the attribute macros, each of whose arguments names
      # a reader, or a writer (`name=`).
      DEFINERS = %i[define_method define_singleton_method alias_method].freeze #: Array[Symbol]
      READERS = %i[attr attr_reader attr_accessor].freeze #: Array[Symbol]
      WRITERS = %i[attr_writer attr_accessor].freeze #: Array[Symbol]

      # The names a text defines a method under: a def, wherever it is
      # written, an alias, define_method or alias_method with a symbol or a
      # string, and the readers and writers attr and its kin make. A name
      # any of them takes that is not a literal gives UNKNOWN.
      #: (Prism::Node) -> Array[Symbol]
      def self.defined_names(node)
        found = [] #: Array[Symbol]
        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          case child
          when Prism::DefNode then found << child.name
          when Prism::AliasMethodNode then found << (literal_name(child.new_name) || UNKNOWN)
          when Prism::CallNode
            arguments = child.arguments&.arguments || []
            found << (literal_name(arguments.first) || UNKNOWN) if DEFINERS.include?(child.name) && arguments.any?
            if READERS.include?(child.name) || WRITERS.include?(child.name)
              arguments.each do |argument|
                name = literal_name(argument)
                next found << UNKNOWN unless name

                found << name if READERS.include?(child.name)
                found << :"#{name}=" if WRITERS.include?(child.name)
              end
            end
          end
          pending.concat(child.compact_child_nodes)
        end
        found
      end

      # The name a symbol or a string spells, nil for any other node.
      #: (Prism::Node?) -> Symbol?
      def self.literal_name(node)
        Literal.symbol(node.unescaped) if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
      end

      # Whether some text can fetch the variable's value without a read
      # that the flow sees: `instance_variable_get` with its name, with a
      # name that is not a literal, or an eval of a string. Such a fetch
      # can hand on the nil of an unset variable, which `@x ||= v` never
      # does.
      #: (Symbol) -> bool
      def fetches?(name) = @fetches_any || @fetched.include?(name)

      # The facts already omit skipped callbacks. A conditional earlier
      # callback may still read the variable, even if it need not run.
      #: (Facts::Controller, String, String, Symbol) -> bool
      def before_read?(host, action, method, name)
        host.callbacks.each do |callback|
          next if (only = callback.only) && !only.include?(action)
          next if callback.except.include?(action)

          called = callback.method or return false
          return !callback.conditional if called == method

          return false if callback.conditional || !clear_before?(host, called, name, Set.new)
        end
        false
      end

      # A helper reached by a callback runs before the action too.
      # Follow the controller's actual method lookup, including overrides.
      #: (Facts::Controller, String, Symbol, Set[String]) -> bool
      def clear_before?(host, called, name, seen)
        return true unless seen.add?(called)

        place = host.defined[called] or return false
        found = (@classes.values + @modules.values).filter_map { _1.defs[called.to_sym] }.find do |entry|
          entry.path == place.path && entry.node.location.start_line == place.line
        end
        found or return false
        clear_expression?(found.node, host, name, seen)
      end

      #: (Prism::Node, Facts::Controller, Symbol, Set[String]) -> bool
      def clear_expression?(node, host, name, seen)
        case node
        when Prism::InstanceVariableReadNode, Prism::InstanceVariableOrWriteNode,
             Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableAndWriteNode
          return false if node.name == name
        when Prism::CallNode
          if !node.receiver || node.receiver.is_a?(Prism::SelfNode)
            return false if %i[send __send__ public_send instance_variable_get].include?(node.name)
            if host.defined.key?(node.name.to_s)
              return false unless clear_before?(host, node.name.to_s, name, seen)
            end
          end
        when Prism::SuperNode, Prism::ForwardingSuperNode, Prism::YieldNode
          return false
        end
        node.compact_child_nodes.all? { clear_expression?(_1, host, name, seen) }
      end

      # The variables the class writes in its instance methods.
      #: (String) -> Set[Symbol]
      def written(owner)
        found = @written[owner]
        return found if found

        names = Set.new #: Set[Symbol]
        @classes.fetch(owner).defs.each_value { |written| Code.writes(written.node).each { names << _1 } }
        @written[owner] = names
      end

      # Whether initialize can be the one way an instance of the class
      # comes to be, so a write in it holds for every reader. That is shown
      # only where the texts name none of the ways Ruby builds or fills an
      # object behind initialize, listed here, and every other program
      # settles nothing through initialize. Some ways reach any class: a
      # loader that allocates (Psych, YAML, Marshal, Oj, Ox, and the hooks
      # they call), a string eval, and a call by a name the text does not
      # spell. Others reach the classes they are on: a mixin of a module the
      # texts do not give whole, a prepend, a block eval or a definition by
      # call, and a loader hook the class defines. Blocking the bad ways one
      # at a time did not converge, so this lists the quiet shapes. Callers
      # outside the texts are taken to build the classes with new: the same
      # closed world the other verdicts take.
      #: (String) -> bool
      def built_by_new?(owner)
        return false if @loud

        chain(owner).none? { @opened.include?(_1) } && family(owner).none? { @opened.include?(_1) }
      end

      # The names that mark a program loud wherever the text spells them,
      # as a call, a symbol, or a string.
      LOUD = %i[
        unsafe_load unsafe_load_file safe_load safe_load_file load_file load_stream parse_stream to_ruby
        init_with encode_with marshal_load marshal_dump _load _dump yaml_tag revive
        remove_instance_variable eval binding bind bind_call
      ].to_set.freeze #: Set[Symbol]

      # A def of one of these says that a loader builds the class.
      HOOKS = %i[init_with encode_with marshal_load marshal_dump _load _dump].to_set.freeze #: Set[Symbol]

      # The libraries that build objects from data without initialize.
      LOADERS = %w[Marshal YAML Psych Oj Ox].to_set.freeze #: Set[String]

      # The calls that reach a method by a name given as an argument.
      BY_NAME = %i[send __send__ public_send method public_method instance_method public_instance_method singleton_method].to_set.freeze #: Set[Symbol]

      # The calls that run a block or a string with a class as self, or
      # define, remove, or rename a method of it.
      REOPENS = %i[
        instance_eval instance_exec class_eval class_exec module_eval module_exec
        define_method define_singleton_method remove_method undef_method alias_method
      ].to_set.freeze #: Set[Symbol]

      # The calls that mix a module into their receiver.
      MIXERS = %i[include extend prepend].to_set.freeze #: Set[Symbol]

      # Modules of Ruby's own that define no initialize and no hook.
      PLAIN_MIXINS = %w[Comparable Enumerable].to_set.freeze #: Set[String]

      # A class body gives its class as host; a module body gives the
      # module's last name as mod, since its own mixins and definitions by
      # call decide whether it is plain; anything else, a def, a block, or
      # the top of a text, gives neither, and a reopening there may be on
      # any class.
      # inst says that self is an instance of a class of the texts, as in
      # the body of its instance method, where a send by a name the text
      # does not spell reaches no class method such as allocate.
      #: (Prism::Node, String?, String?, ?bool) -> void
      def opens(node, host, mod, inst = false)
        case node
        when Prism::ClassNode
          host = absolute(node.constant_path.slice, host ? [host] : [])
          mod = nil
          inst = false
        when Prism::ModuleNode
          host = nil
          inst = false
          mod = node.constant_path.slice.split("::").last
        when Prism::BlockNode, Prism::SingletonClassNode, Prism::LambdaNode
          host = mod = nil
          inst = false
        when Prism::DefNode
          @opened << host if host && HOOKS.include?(node.name)
          inst = !host.nil? && node.receiver.nil?
          host = mod = nil
        when Prism::AliasMethodNode
          names = [node.new_name, node.old_name]
          touch(nil, host, mod) unless names.all? { _1.is_a?(Prism::SymbolNode) && !BUILDERS.include?(_1.unescaped) }
        when Prism::SymbolNode, Prism::StringNode
          @loud = true if LOUD.include?(Literal.symbol(node.unescaped))
        when Prism::ConstantReadNode, Prism::ConstantPathNode
          @loud = true if LOADERS.include?(node.name.to_s)
        when Prism::CallNode
          @loud = true if LOUD.include?(node.name)
          args = node.arguments&.arguments || []
          if BY_NAME.include?(node.name)
            first = args.first
            on_self = node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
            @loud = true unless first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) || (inst && on_self)
          elsif REOPENS.include?(node.name)
            # A literal string is read as the code it is, run where the text
            # gives no host; any other string is code the text does not give.
            # A block is given, but the defs in it are not the ones the
            # verdict reads, so the receiver is opened, except for an object
            # that instance_eval or instance_exec runs on, which is built
            # already.
            args.each do |arg|
              if arg.is_a?(Prism::StringNode)
                code = Prism.parse(arg.unescaped)
                code.success? && !Code.allocates?(code.value) ? opens(code.value, nil, nil) : @loud = true
              elsif %i[instance_eval class_eval module_eval].include?(node.name) && arg.equal?(args.first)
                @loud = true
              end
            end
            @loud = true if node.block.nil? && args.empty? && %i[instance_eval class_eval module_eval].include?(node.name)
            touch(node.receiver, host, mod) unless %i[instance_eval instance_exec].include?(node.name) || builds_nothing?(node.name, args)
          elsif MIXERS.include?(node.name)
            on_self = node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
            # A module's own mixins are read when the module is mixed in,
            # and extend changes no instance.
            unless mod && on_self
              known = node.name == :extend ? on_self && host : node.name == :include && args.all? { plain_mixin?(_1) }
              touch(node.receiver, host, mod) unless known
            end
          end
        end
        node.compact_child_nodes.each { opens(_1, host, mod, inst) }
      end

      # The receiver of a reopening call names the classes it opens: self
      # in a class body is that class, in a module body it makes the
      # module not plain, a constant names the classes of the texts it may
      # be, `X.singleton_class` is X's, and anything else may be any class.
      #: (Prism::Node?, String?, String?) -> void
      def touch(receiver, host, mod)
        receiver = receiver.receiver if receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && receiver.receiver
        case receiver
        when nil, Prism::SelfNode
          if host then @opened << host
          elsif mod then @hooked << mod
          else @loud = true
          end
        when Prism::ConstantReadNode, Prism::ConstantPathNode
          written = receiver.slice.delete_prefix("::")
          @classes.each_key { @opened << _1 if _1 == "::#{written}" || _1.end_with?("::#{written}") }
          @hooked << written.split("::").last
        else
          @loud = true
        end
      end

      # The calls that remove or rename a method by literal names. A
      # define_method stays open: the writes in its block are not a def's.
      BY_LITERAL = %i[remove_method undef_method alias_method].to_set.freeze #: Set[Symbol]

      # The names whose def decides how an object is built.
      BUILDERS = %w[initialize new allocate].to_set.freeze #: Set[String]

      # Whether a removal or renaming by call names only methods that do
      # not build: every name is a literal and none is initialize, new, or
      # allocate.
      #: (Symbol, Array[Prism::Node]) -> bool
      def builds_nothing?(name, args)
        return false unless BY_LITERAL.include?(name)

        !args.empty? && args.all? { (_1.is_a?(Prism::SymbolNode) || _1.is_a?(Prism::StringNode)) && !BUILDERS.include?(_1.unescaped) }
      end

      # Whether a tree names allocate, which the allocations of the texts
      # read only outside strings.
      #: (Prism::Node) -> bool
      def self.allocates?(node)
        case node
        when Prism::CallNode then return true if node.name == :allocate
        when Prism::SymbolNode, Prism::StringNode then return true if node.unescaped == "allocate"
        end
        node.compact_child_nodes.any? { allocates?(_1) }
      end

      # The hooks Ruby runs when a module is mixed in, and Active Support's
      # blocks that run on the class that includes a concern.
      MIX_HOOKS = %i[included extended prepended append_features prepend_features extend_object].to_set.freeze #: Set[Symbol]

      # Reads each module body of the texts: whether it defines initialize
      # or a hook, and the modules its own body mixes in.
      #: (Prism::Node, String?) -> void
      def modules_of(node, mod)
        case node
        when Prism::ModuleNode
          mod = node.constant_path.slice.split("::").last
          @mixes[mod] ||= []
        when Prism::ClassNode
          mod = nil
        when Prism::DefNode
          @hooked << mod if mod && (node.name == :initialize && node.receiver.nil? || MIX_HOOKS.include?(node.name))
          mod = nil unless node.receiver.nil? && MIX_HOOKS.include?(node.name)
        when Prism::BlockNode, Prism::LambdaNode
          mod = nil
        when Prism::CallNode
          if mod
            @hooked << mod if node.receiver.nil? && node.block && MIX_HOOKS.include?(node.name)
            on_self = node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
            (@mixes[mod] ||= []).concat(node.arguments&.arguments || []) if on_self && %i[include prepend].include?(node.name)
          end
        end
        node.compact_child_nodes.each { modules_of(_1, mod) }
      end

      # A module the texts give whole, with no initialize and no hook that
      # runs when it is mixed in, whose own mixins are plain too, or one of
      # Ruby's own listed above.
      #: (Prism::Node, ?Set[String]) -> bool
      def plain_mixin?(node, seen = Set.new)
        return false unless node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)

        written = node.slice.delete_prefix("::")
        return true if PLAIN_MIXINS.include?(written)

        short = written.split("::").last.to_s
        return true if seen.include?(short)

        seen << short
        mixes = @mixes[short] or return false
        !@hooked.include?(short) && mixes.all? { plain_mixin?(_1, seen) }
      end

      # A call to allocate can hand an instance to a reader without ever
      # entering initialize. A factory inherited from a superclass can
      # allocate any of its descendants. An unresolved receiver stays open.
      #: (String) -> bool
      def bypass?(owner)
        @allocations.any? do |host|
          next true unless host && @classes.key?(host)

          @classes.each_key.any? do |candidate|
            candidate.end_with?(host) && (descends?(owner, candidate) || descends?(candidate, owner))
          end
        end
      end

      #: (Prism::Node, String?) -> void
      def allocations(node, host)
        case node
        when Prism::ClassNode
          host = absolute(node.constant_path.slice, host ? [host] : [])
        when Prism::ModuleNode, Prism::BlockNode, Prism::SingletonClassNode
          host = nil
        when Prism::DefNode
          host = nil unless node.receiver.is_a?(Prism::SelfNode)
        when Prism::SymbolNode, Prism::StringNode
          # A method handle can travel to an unknown caller or bind to a
          # different class. The name alone gives no reliable receiver.
          @allocations << nil if node.unescaped == "allocate"
        when Prism::CallNode
          if node.name == :allocate
            receiver = node.receiver
            if receiver.nil? || receiver.is_a?(Prism::SelfNode)
              @allocations << host
            elsif receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode)
              @allocations << absolute(receiver.slice, [])
            else
              @allocations << nil
            end
          end
        end
        node.compact_child_nodes.each { allocations(_1, host) }
      end

      # A visibility modifier, conditional or a loop can wrap a reader.
      # A block may run with a different self.
      #: (Prism::Node, String?) -> void
      def readers(node, owner)
        case node
        when Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode, Prism::DefNode then return
        when Prism::BlockNode then owner = nil
        when Prism::CallNode then reader(node, owner)
        end
        node.compact_child_nodes.each { readers(_1, owner) }
      end

      # These calls install methods whose bodies have no Prism read node.
      # A module can supply such a method to more than one class.
      #: (Prism::CallNode, String?) -> void
      def reader(node, owner)
        return unless %i[attr attr_reader attr_accessor].include?(node.name)

        host = node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode) ? owner : nil
        names = (@readers[host] ||= Set.new)
        node.arguments&.arguments&.each do |arg|
          case arg
          when Prism::SymbolNode, Prism::StringNode then names << :"@#{arg.unescaped}"
          when Prism::TrueNode, Prism::FalseNode then next
          else names << :*
          end
        end
      end

      #: (String, Symbol) -> bool
      def reader?(owner, name)
        return false if @readers.empty?

        @readers.any? do |host, names|
          (names.include?(name) || names.include?(:*)) &&
            (!host || descends?(owner, host) || descends?(host, owner))
        end
      end

      # The class and every class the texts derive from it.
      #: (String) -> Array[String]
      def family(owner) = @classes.keys.select { descends?(_1, owner) }

      #: (String, String) -> bool
      def descends?(name, owner) = chain(name).include?(owner)

      # Whether a record can be made of the class or a subclass: it is a
      # model the facts name, the texts write it under ActiveRecord::Base,
      # or a model descends from it, as one under a gem's abstract class.
      #: (String, Set[String]) -> bool
      def record?(owner, models)
        chain(owner).any? { |name| models.include?(name.delete_prefix("::")) || name == "::ActiveRecord::Base" } ||
          family(owner).any? { models.include?(_1.delete_prefix("::")) }
      end

      # The class and the classes above it that the texts define, nearest
      # first, up to the first that the texts do not define.
      #: (String, ?Array[String]) -> Array[String]
      def chain(name, names = [])
        return names if names.include?(name)

        names << name
        above = @classes[name]&.superclass
        above ? chain(above, names) : names
      end

      # The def a call on self reaches from the class: its own, or the
      # nearest class above it that the texts define.
      #: (String, Symbol) -> [String, Def]?
      def find(owner, name)
        chain(owner).each do |at|
          found = @classes[at]&.defs&.[](name)
          return [at, found] if found
        end
        nil
      end

      #: (Prism::Node) -> Array[Symbol]
      def self.writes(node)
        names = [] #: Array[Symbol]
        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          case child
          when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode,
               Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode
            names << child.name
          end
          pending.concat(child.compact_child_nodes)
        end
        names
      end

      #: (Prism::Node) -> void
      def fetches(node)
        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          pending.concat(child.compact_child_nodes)
          next unless child.is_a?(Prism::CallNode)

          first = child.arguments&.arguments&.first
          case child.name
          when :instance_variable_get
            case first
            when Prism::SymbolNode, Prism::StringNode then @fetched << Literal.symbol(first.unescaped)
            else @fetches_any = true
            end
          when :eval, :instance_eval, :class_eval, :module_eval
            @fetches_any = true if first
          end
        end
      end

      # Whether the node holds `@name ||= v`.
      #: (Prism::Node, Symbol) -> bool
      def self.replaces?(node, name)
        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          return true if child.is_a?(Prism::InstanceVariableOrWriteNode) && child.name == name
          pending.concat(child.compact_child_nodes)
        end
        false
      end

      #: (Prism::Node) -> Array[Prism::InstanceVariableReadNode]
      def self.reads(node)
        found = [] #: Array[Prism::InstanceVariableReadNode]
        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          found << child if child.is_a?(Prism::InstanceVariableReadNode)
          pending.concat(child.compact_child_nodes)
        end
        found
      end

      private

      # `owner` is the absolute name of the class whose body holds the
      # node; nil in a module, where a def's reads count as reads of no
      # settled place; :singleton where a def is the class's own and reads
      # the class's variables, not an instance's.
      #: (Prism::Node, Array[String], String, (String | :singleton)?) -> void
      def visit(node, nesting, path, owner)
        case node
        when Prism::ClassNode
          inner = [*nesting, absolute(node.constant_path.slice, nesting)]
          name = inner.last.to_s
          body = (@classes[name] ||= Body.new)
          written = node.superclass&.slice
          body.superclass ||= resolve(written, nesting, name) if written
          statements(node.body, inner, path, name, body)
        when Prism::ModuleNode
          inner = [*nesting, absolute(node.constant_path.slice, nesting)]
          node.body&.compact_child_nodes&.each { visit(_1, inner, path, nil) }
        when Prism::SingletonClassNode
          node.body&.compact_child_nodes&.each { visit(_1, nesting, path, :singleton) }
        when Prism::DefNode
          if owner.nil? && node.receiver.nil?
            Code.reads(node).each { @module_reads << _1.name }
            if (source = nesting.last)
              concern = (@modules[source] ||= Body.new)
              concern.defs[node.name] = Def.new(node:, path:, visibility: :public)
            end
          end
        when Prism::CallNode
          reader(node, nil) if owner.nil?
          node.compact_child_nodes.each { visit(_1, nesting, path, owner) }
        else node.compact_child_nodes.each { visit(_1, nesting, path, owner) }
        end
      end

      # The statements of a class body: its defs with their visibility,
      # the symbols it names, and the reads outside a def, which run with
      # no write before them that the text shows.
      #: (Prism::Node?, Array[String], String, String, Body) -> void
      def statements(node, nesting, path, owner, body)
        visibility = :public
        list = node.is_a?(Prism::StatementsNode) ? node.body : [] #: Array[Prism::Node]
        list.each do |child|
          if child.is_a?(Prism::DefNode) && child.receiver.nil?
            body.defs[child.name] = Def.new(node: child, path:, visibility:)
            next
          end
          readers(child, owner)
          if child.is_a?(Prism::CallNode) && child.receiver.nil? && %i[private protected public].include?(child.name)
            arguments = child.arguments&.arguments || []
            visibility = child.name if arguments.empty?
            arguments.each do |argument|
              case argument
              when Prism::DefNode then body.defs[argument.name] = Def.new(node: argument, path:, visibility: child.name)
              when Prism::SymbolNode
                name = Literal.symbol(argument.unescaped)
                found = body.defs[name]
                body.defs[name] = found.with(visibility: child.name) if found
              end
            end
            next
          end
          case child
          when Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode then visit(child, nesting, path, owner)
          else
            symbols(child).each { body.named << _1 }
            Code.reads(child).each { body.loose << [path, _1] }
          end
        end
      end

      #: (Prism::Node) -> Array[Symbol]
      def symbols(node)
        found = [] #: Array[Symbol]
        pending = [node] #: Array[Prism::Node]
        until pending.empty?
          child = pending.pop or break
          found << Literal.symbol(child.unescaped) if child.is_a?(Prism::SymbolNode)
          pending.concat(child.compact_child_nodes)
        end
        found
      end

      #: (String, Array[String]) -> String
      def absolute(written, nesting)
        return written if written.start_with?("::")

        "#{nesting.last}::#{written}"
      end

      # A superclass as written, by the nesting Ruby looks it up through,
      # among the classes the texts define, else from the top.
      #: (String, Array[String], String) -> String
      def resolve(written, nesting, defining)
        return written if written.start_with?("::")

        nesting.reverse.map { "#{_1}::#{written}" }.find { _1 != defining && @classes.key?(_1) } || "::#{written}"
      end
    end

    # The reads of one variable of one class and its subclasses, and
    # whether each is settled.
    class Verdict
      # @rbs @code: Code
      # @rbs @controllers: Array[Facts::Controller]
      # @rbs @owner: String
      # @rbs @name: Symbol
      # @rbs @memo: Hash[[String, Symbol, bool], bool]
      # @rbs @calls: Hash[[String, Symbol], Array[bool]]

      #: (Code, Array[Facts::Controller], String, Symbol) -> void
      def initialize(code, controllers, owner, name)
        @code = code
        @controllers = controllers
        @owner = owner
        @name = name
        @memo = {}
        @calls = Hash.new { |hash, at| hash[at] = [] }
      end

      # A plain gem can have callers outside the checked files. Only its
      # constructor can establish a value for all those callers.
      # Active Record builds a record it reads from the database with
      # allocate and init_with, so initialize does not run for that record.
      #: (bool, ?Set[String]) -> Variable
      def variable(plain, models = Set.new)
        constructor = @code.find(@owner, :initialize)&.last unless @code.record?(@owner, models)
        if constructor && Code.writes(constructor.node).include?(@name)
          return verdict(nil, nil, "allocate can bypass initialize") if @code.bypass?(@owner)
          return verdict(nil, nil, "a loader or reflection in the program can build or fill the object without initialize") unless @code.built_by_new?(@owner)

          flow = Flow.new(self, @owner, @name, halts: false, inline: Set[constructor.node], at: @code.find(@owner, :initialize)&.first)
          if reader?
            # A descendant can expose the reader without running this initializer.
            unless @code.family(@owner).all? { @code.find(_1, :initialize)&.last == constructor }
              return verdict(nil, nil, "a subclass can skip the write in initialize")
            end
            flow.run(constructor.node.parameters, false)
          end
          after = flow.run(constructor.node.body, false)
          return verdict(nil, nil, nil) if flow.unsettled.empty? && !flow.early_return && after == true
        end
        return verdict(nil, nil, "a generated reader can run before a write") if @code.reader?(@owner, @name)
        return verdict(nil, nil, "initialize does not settle every read") if plain && !only_replaced?

        family = @code.family(@owner)
        family.each do |klass|
          @code.classes.fetch(klass).loose.each do |path, read|
            return verdict(path, read.location.start_line, "the body of #{klass} reads it outside a method") if read.name == @name
          end
        end
        return verdict(nil, nil, "a module reads it") if @code.module_reads.include?(@name)

        defs = family.flat_map { |klass| @code.classes.fetch(klass).defs.map { |name, found| [klass, name, found] } } #: Array[[String, Symbol, Def]]
        entries = settle(defs)
        first = nil #: [String, Integer, String]?
        defs.each do |klass, name, written|
          Flow.new(self, klass, @name, halts: false).tap { _1.run(written.node.body, entries.fetch([klass, name])) }.unsettled.each do |read|
            row = [written.path, read.start_line, why(klass, name, written)] #: [String, Integer, String]
            first = row if first.nil? || (row <=> first).to_i.negative?
          end
        end
        return verdict(nil, nil, nil) unless first

        verdict(first[0], first[1], first[2])
      end

      # Whether the def that a call on self reaches from the class writes
      # the variable on every path that returns. With halts, a path that
      # renders or redirects ends too, as a before_action's does.
      #: (String, Symbol, bool) -> bool
      def writes?(klass, name, halts)
        key = [klass, name, halts] #: [String, Symbol, bool]
        return @memo.fetch(key) if @memo.key?(key)

        @memo[key] = false
        found = @code.find(klass, name) or return false
        if halts
          controller = @controllers.find { _1.name == klass } or return false
          place = controller.defined[name.to_s] or return false
          return false unless place.path == found.last.path && place.line == found.last.node.location.start_line
        end

        # A return ends this method but its caller can still read the
        # variable. The paths that reach the last statement are not enough.
        flow = Flow.new(self, klass, @name, halts:)
        @memo[key] = flow.run(found.last.node.body, false) != false && !flow.early_return
      end

      #: (Symbol, bool) -> bool
      def ends?(name, halts) = @code.ends?(name, halts)

      # The def a call on self reaches, by where it is written.
      #: (String, Symbol) -> [String, Symbol]?
      def target(klass, name)
        found = @code.find(klass, name) or return nil
        [found.first, name]
      end

      # A call site of a def, with whether the variable is written there.
      #: ([String, Symbol], bool) -> void
      def called(key, written) = @calls[key] << written

      #: () -> bool
      def reader? = @code.reader?(@owner, @name)

      # Whether a def of the class's family or ancestors, a module, a
      # generated reader, or a fetch by name may read the variable.
      #: () -> bool
      def read_anywhere?
        return true if reader? || fetched? || module_read?

        (@code.family(@owner) + @code.chain(@owner)).uniq.any? do |klass|
          @code.classes[klass]&.defs&.each_value&.any? { |found| Code.reads(found.node).any? { _1.name == @name } }
        end
      end

      #: () -> bool
      def module_read? = @code.module_reads.include?(@name)

      #: (Symbol) -> bool
      def may_define?(name) = @code.may_define?(name)

      # Each def a call on self of the name may reach from an object of the
      # class or of a class the texts derive from it.
      #: (String, Symbol) -> Array[[String, Def]]
      def reached(klass, name) = @code.family(klass).filter_map { @code.find(_1, name) }.uniq { _1.last.node }

      # The def of the name above the class, where super goes.
      #: (String, Symbol) -> [String, Def]?
      def above(klass, name)
        parent = @code.chain(klass)[1] or return nil
        @code.find(parent, name)
      end

      # The name of the def whose body holds the node, read from the
      # family's defs.
      #: (Prism::Node) -> Symbol?
      def enclosing(node)
        offset = node.location.start_offset
        (@code.family(@owner) + @code.chain(@owner)).uniq.each do |klass|
          @code.classes[klass]&.defs&.each do |name, found|
            location = found.node.location
            return name if location.start_offset <= offset && offset < location.end_offset
          end
        end
        nil
      end

      # Whether some text can fetch the value without a read the flow sees.
      #: () -> bool
      def fetched? = @code.fetches?(@name)

      private

      #: (String?, Integer?, String?) -> Variable
      def verdict(path, line, reason) = Variable.new(owner: @owner, name: @name.to_s, path:, line:, reason:)

      # A plain gem's callers can call any method first, so every def
      # starts with the variable unset. It is settled when no def, no body
      # outside a def, and no module reads it, and only `@x ||= v` takes it:
      # the nil it finds goes nowhere.
      #: () -> bool
      def only_replaced?
        return false if fetched? || @code.module_reads.include?(@name)

        classes = @code.family(@owner) | @code.chain(@owner)
        replaced = classes.any? do |klass|
          @code.classes[klass]&.defs&.each_value&.any? { |found| Code.replaces?(found.node, @name) }
        end
        return false unless replaced

        classes.all? do |klass|
          body = @code.classes[klass] or next true
          body.loose.none? { |_, read| read.name == @name } && body.defs.each_value.all? do |found|
            Flow.new(self, klass, @name, halts: false).tap { _1.run(found.node.body, false) }.unsettled.empty?
          end
        end
      end

      # Whether each def starts with the variable written: an action when
      # every controller that runs it writes it first, a private or
      # protected def when every call of it in the class sits after a
      # write. The calls are read again until nothing changes; each round
      # can only add a def, since a written start never makes a call less
      # written.
      #: (Array[[String, Symbol, Def]]) -> Hash[[String, Symbol], bool]
      def settle(defs)
        entries = defs.to_h { |klass, name, found| [[klass, name], found.visibility == :public && action?(klass, name, found)] } #: Hash[[String, Symbol], bool]
        loop do
          @calls = Hash.new { |hash, at| hash[at] = [] } #: Hash[[String, Symbol], Array[bool]]
          defs.each { |klass, name, found| Flow.new(self, klass, @name, halts: false).run(found.node.body, entries.fetch([klass, name])) }
          calls = @calls
          changed = false
          defs.each do |klass, name, found|
            next if found.visibility == :public || named?(name)

            sites = calls.fetch([klass, name], [])
            now = !sites.empty? && sites.all?
            changed ||= now != entries[[klass, name]]
            entries[[klass, name]] = now
          end
          return entries unless changed
        end
      end

      # An action that each controller running it reaches through a
      # before_action that writes the variable. A def no controller runs
      # as an action is not settled.
      #: (String, Symbol, Def) -> bool
      def action?(klass, name, found)
        place = Facts::Place.new(path: found.path, line: found.node.location.start_line)
        running = @controllers.select { _1.actions.include?(name.to_s) && _1.defined[name.to_s] == place }
        !running.empty? && running.all? { |controller| before?(controller, name.to_s) }
      end

      #: (Facts::Controller, String) -> bool
      def before?(controller, action)
        controller.callbacks.any? do |callback|
          method = callback.method
          next false unless method && !callback.conditional
          next false if (only = callback.only) && !only.include?(action)
          next false if callback.except.include?(action)

          writes?(controller.name, method.to_sym, true)
        end
      end

      #: (Symbol) -> bool
      def named?(name) = @code.family(@owner).any? { @code.classes.fetch(_1).named.include?(name) }

      #: (String, Symbol, Def) -> String
      def why(klass, name, found)
        if found.visibility == :public
          return "#{klass}##{name} reads it before a write" unless @controllers.any? { _1.actions.include?(name.to_s) }

          "#{klass}##{name} is an action that no before_action writes it for"
        elsif named?(name)
          "#{klass}##{name} is named by a symbol, so Rails or a send can run it before a write"
        else
          "#{klass}##{name} is called before a write, or nothing in the class calls it"
        end
      end
    end

    # One walk of a def's body in the order Ruby runs it, with whether the
    # variable is written: true, false, or :gone where the path has ended.
    # A write in a block, a loop, or the right side of `and` and `or` may
    # not run, so it does not count after them; a read in one counts as a
    # read at the place the code is.
    class Flow
      # @rbs!
      #   type state = bool | :gone

      # Where the variable is read while it may be unset.
      attr_reader :early_return #: bool
      attr_reader :unsettled #: Array[Prism::Location]
      # Each return the flow reached, with whether the variable was written
      # there, and the state at each call whose offset the caller probes.
      attr_reader :returns #: Array[[Prism::ReturnNode, bool]]
      attr_reader :probed #: Hash[Integer, state]

      # @rbs @verdict: Verdict
      # @rbs @klass: String
      # @rbs @name: Symbol
      # @rbs @halts: bool
      # @rbs @probes: Set[Integer]
      # @rbs @inline: Set[Prism::DefNode]?
      # @rbs @at: String

      # With inline, the flow follows every call on self that runs while the
      # variable is unset into each def it may reach, and counts that def's
      # reads at the state of the call: the constructor settles the variable
      # only when nothing it runs before the write reads it. `at` is the
      # class whose body holds the def the flow reads, where super starts.
      #: (Verdict, String, Symbol, halts: bool, ?probes: Set[Integer], ?inline: Set[Prism::DefNode]?, ?at: String?) -> void
      def initialize(verdict, klass, name, halts:, probes: Set.new, inline: nil, at: nil)
        @verdict = verdict
        @klass = klass
        @inline = inline
        @at = at || klass
        @name = name
        @halts = halts
        @early_return = false
        @unsettled = []
        @returns = []
        @probes = probes
        @probed = {}
      end

      #: (Prism::Node?, bool) -> state
      def run(node, written) = node ? step(node, written) : written

      private

      #: (state, state) -> state
      def meet(left, right)
        return right if left == :gone
        return left if right == :gone

        left && right
      end

      #: (Prism::Node?, state) -> state
      def step(node, state)
        return state if state == :gone || node.nil?

        case node
        when Prism::InstanceVariableReadNode
          @unsettled << node.location if node.name == @name && !state
          state
        when Prism::InstanceVariableWriteNode
          after = step(node.value, state)
          after == :gone || node.name != @name ? after : true
        when Prism::InstanceVariableOrWriteNode
          # `@x ||= v` reads an unset @x only to write v over it: the nil
          # goes nowhere, so the read needs no write before it, unless
          # some text can fetch the value in another way.
          @unsettled << node.name_loc if node.name == @name && !state && @verdict.fetched?
          after = step(node.value, state)
          after == :gone || node.name != @name ? after : true
        when Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableAndWriteNode
          @unsettled << node.name_loc if node.name == @name && !state
          after = step(node.value, state)
          after == :gone || node.name != @name ? after : true
        when Prism::MultiWriteNode
          after = step(node.value, state)
          targets = [*node.lefts, node.rest, *node.rights].compact
          after != :gone && targets.any? { _1.is_a?(Prism::InstanceVariableTargetNode) && _1.name == @name } ? true : after
        when Prism::StatementsNode
          node.body.inject(state) { |at, child| step(child, at) }
        when Prism::ParenthesesNode then step(node.body, state)
        when Prism::BeginNode
          body = step(node.else_clause, step(node.statements, state))
          rescued = rescues(node.rescue_clause, state)
          ensured = step(node.ensure_clause&.statements, state)
          ensured == :gone ? :gone : meet(body, rescued)
        when Prism::RescueModifierNode then meet(step(node.expression, state), step(node.rescue_expression, state))
        when Prism::IfNode
          at = step(node.predicate, state)
          meet(step(node.statements, at), node.subsequent ? step(node.subsequent, at) : at)
        when Prism::UnlessNode
          at = step(node.predicate, state)
          meet(step(node.statements, at), node.else_clause ? step(node.else_clause, at) : at)
        when Prism::ElseNode then step(node.statements, state)
        when Prism::CaseNode, Prism::CaseMatchNode
          at = step(node.predicate, state)
          branches = node.conditions.map do |branch|
            case branch
            when Prism::WhenNode then step(branch.statements, branch.conditions.inject(at) { |each, condition| step(condition, each) })
            else step(branch.statements, step(branch.pattern, at))
            end
          end
          [*branches, node.else_clause ? step(node.else_clause, at) : at].inject { |left, right| meet(left, right) } || at
        when Prism::WhileNode, Prism::UntilNode
          at = step(node.predicate, state)
          step(node.statements, at)
          at
        when Prism::AndNode, Prism::OrNode
          at = step(node.left, state)
          step(node.right, at)
          at
        when Prism::ReturnNode, Prism::BreakNode, Prism::NextNode
          @early_return = true if node.is_a?(Prism::ReturnNode) && !state
          @returns << [node, state == true] if node.is_a?(Prism::ReturnNode)
          step(node.arguments, state)
          :gone
        when Prism::BlockNode, Prism::LambdaNode
          step(node.body, state)
          state
        when Prism::SuperNode, Prism::ForwardingSuperNode
          @unsettled << node.location if !state && @verdict.reader?
          after = node.compact_child_nodes.inject(state) { |at, child| step(child, at) }
          inline_super(node, after)
          after
        when Prism::SelfNode, Prism::YieldNode
          @unsettled << node.location if !state && @verdict.reader?
          # Self handed on before the write lets any def that reads the
          # variable run on it.
          @unsettled << node.location if !state && @inline && node.is_a?(Prism::SelfNode) && @verdict.read_anywhere?
          node.compact_child_nodes.inject(state) { |at, child| step(child, at) }
        when Prism::DefNode then state
        when Prism::CallNode then call(node, state)
        else node.compact_child_nodes.inject(state) { |at, child| step(child, at) }
        end
      end

      #: (Prism::RescueNode?, state) -> state
      def rescues(clause, state)
        return :gone unless clause

        meet(step(clause.statements, state), rescues(clause.subsequent, state))
      end

      #: (Prism::CallNode, state) -> state
      def call(node, state)
        # A call on self is the call's own business below, not self handed on.
        at = node.receiver.is_a?(Prism::SelfNode) ? state : step(node.receiver, state)
        at = step(node.arguments, at)
        block = node.block
        step(block, at) if block
        @probed[node.location.start_offset] = at if @probes.include?(node.location.start_offset)
        return at if at == :gone

        on_self = node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
        return at unless on_self
        return :gone if node.receiver.nil? && @verdict.ends?(node.name, @halts)

        # A helper can call the reader before the first write.
        @unsettled << node.location if !at && @verdict.reader?
        inline_call(node) if !at && @inline
        key = @verdict.target(@klass, node.name) or return at
        @verdict.called(key, at == true)
        at == true || @verdict.writes?(@klass, node.name, @halts) ? true : at
      end

      # The calls on self that reach a method by a name the text does not
      # give, hand out a callable of one, run a string, or fetch the variable
      # itself. Each is read as reaching every def of the class.
      DYNAMIC = [*ClosedWorld::SENDS, *ClosedWorld::METHOD_OBJECTS, *ClosedWorld::STRING_EVALS,
                 :instance_variable_get, :binding, :method_missing].to_set.freeze #: Set[Symbol]

      # Counts the reads of each def a call on self may reach while the
      # variable is unset, at that state. A block handed over by a variable
      # to a call that runs it with the object as self can be any code.
      #: (Prism::CallNode) -> void
      def inline_call(node)
        inline = @inline or return
        handed = node.block.is_a?(Prism::BlockArgumentNode) && ClosedWorld::BODIES.include?(node.name)
        if DYNAMIC.include?(node.name) || handed
          @unsettled << node.location if @verdict.read_anywhere?
          return
        end

        reached = @verdict.reached(@klass, node.name)
        # A method the texts do not define may yield self or return it, as
        # tap, then, and itself do, and the read comes first through it.
        # Only the methods of Kernel known to do neither keep the variable,
        # and only while no text gives the name a method of its own.
        unresolved = reached.empty? && !(NEITHER_YIELD_NOR_RETURN_SELF.include?(node.name) && !@verdict.may_define?(node.name))
        @unsettled << node.location if unresolved && @verdict.read_anywhere?
        @unsettled << node.location if reached.empty? && @verdict.module_read?
        reached.each { |klass, found| inline_def(klass, found.node, inline) }
      end

      # Kernel's methods that hand self to no block and do not return it.
      NEITHER_YIELD_NOR_RETURN_SELF = %i[
        raise fail puts print warn format sprintf Integer Float String Array Hash Rational Complex
        require require_relative rand srand sleep lambda proc loop block_given? caller abort exit at_exit
      ].to_set.freeze #: Set[Symbol]

      # super in the constructor, or in a def the constructor runs, reaches
      # the def of the same name above the class that holds it.
      #: (Prism::Node, state) -> void
      def inline_super(node, state)
        inline = @inline or return
        return unless state == false

        method = @verdict.enclosing(node) or return
        above = @verdict.above(@at, method) or return
        inline_def(above.first, above.last.node, inline)
      end

      #: (String, Prism::DefNode, Set[Prism::DefNode]) -> void
      def inline_def(klass, found, inline)
        return unless inline.add?(found)

        flow = Flow.new(@verdict, @klass, @name, halts: false, inline:, at: klass)
        flow.run(found.body, false)
        @unsettled.concat(flow.unsettled)
      end
    end
  end
end

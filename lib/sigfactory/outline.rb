# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require_relative "facts"
require_relative "specs"
require_relative "reassigned"

module Sigfactory
  # The classes and modules a Ruby text defines, read from the text alone,
  # for code the app's autoloaders do not load, such as its tests: Reflect
  # never sees that code, so its shape comes from what the text states. A
  # namespace here is what the text says of it: its methods as
  # Method#parameters would give them once the text is loaded, with their
  # visibility; its constants; and the superclass and mixins as written,
  # with the nesting they were written in. Which class or module a written
  # name means depends on names this text cannot see, so the caller
  # resolves them. It knows Prism and nothing of Steep, Rails, or files,
  # but for Active Support's delegate, which every Rails app has.
  # Where the text does not settle something, such as a method a block
  # defines or a class whose name depends on what another file defines, it
  # records nothing for it.
  module Outline
    # Unlike a constant, the unnamed module has no lexical nesting.
    ROUTES = "Rails.application.routes.url_helpers" #: String

    # A constant path as the text writes it, such as "Foo::Bar" or
    # "::Foo", with the names of the classes and modules lexically around
    # it, innermost first, as Module.nesting gives them there.
    Reference = Data.define(
      :path, #: String
      :nesting #: Array[String]
    )

    # One class or module as one text or several state it. record is set
    # for a class that Struct.new or Data.define with literal members
    # makes, and then superclass names Struct or Data.
    Namespace = Data.define(
      :name, #: String
      :kind, #: String
      :superclass, #: Reference?
      :includes, #: Array[Reference]
      :extends, #: Array[Reference]
      :constants, #: Array[String]
      :private_constants, #: Array[String]
      :defined_methods, #: Array[Facts::Method]
      :record, #: Facts::Record?
      :ran, #: Array[String]
      :tests #: (Reference | false)?
    )

    class Namespace
      # ran holds each statement of the body that calls a method on self
      # with literal arguments alone, as `fixtures :all`, and each
      # `require "name"` at the top of a text that opens the class or
      # module, each as Ran writes it: a library can answer names on a
      # class once such a statement has run. tests is what the body names
      # with Action View's `tests`: the constant as written, false for an
      # argument that is no constant, nil where the body calls no `tests`.
      # @rbs name: String
      # @rbs kind: String
      # @rbs superclass: Reference?
      # @rbs includes: Array[Reference]
      # @rbs extends: Array[Reference]
      # @rbs constants: Array[String]
      # @rbs private_constants: Array[String]
      # @rbs defined_methods: Array[Facts::Method]
      # @rbs record: Facts::Record?
      # @rbs ran: Array[String]
      # @rbs tests: (Reference | false)?
      #: (name: String, kind: String, superclass: Reference?, includes: Array[Reference], extends: Array[Reference], constants: Array[String], private_constants: Array[String], defined_methods: Array[Facts::Method], record: Facts::Record?, ?ran: Array[String], ?tests: (Reference | false)?) -> void
      def initialize(name:, kind:, superclass:, includes:, extends:, constants:, private_constants:, defined_methods:, record:, ran: [], tests: nil) = super
    end

    # A call with literal arguments alone, as Namespace#ran holds it: the
    # name and each argument as written, `fixtures :all`. nil for a call
    # with a receiver, a block, or an argument that is no symbol, string,
    # or number.
    # @rbs node: Prism::CallNode
    #: (Prism::CallNode) -> String?
    def self.ran(node)
      return nil unless node.receiver.nil? && node.block.nil?

      arguments = node.arguments&.arguments || []
      literal = arguments.all? { _1.is_a?(Prism::SymbolNode) || (_1.is_a?(Prism::StringNode) && !_1.heredoc?) || _1.is_a?(Prism::IntegerNode) }
      return nil unless literal

      [node.name.to_s, arguments.map(&:slice).join(", ")].reject(&:empty?).join(" ")
    end

    # Ruby makes these instance methods private wherever they are defined.
    ALWAYS_PRIVATE = %w[initialize initialize_copy initialize_clone initialize_dup respond_to_missing?].freeze #: Array[String]

    # The parameters Ruby gives a method that takes `...`.
    FORWARDING = [Facts::Parameter.new(kind: "rest", name: "*"), Facts::Parameter.new(kind: "keyrest", name: "**"),
                  Facts::Parameter.new(kind: "block", name: "&")].freeze #: Array[Facts::Parameter]

    # Every constant the text names, as written, with the names of the
    # classes and modules lexically around it, innermost first, as
    # Module.nesting gives them there when each name means what it says. A
    # path such as Net::HTTP is one reference, and the name a class or
    # module statement defines is none. A text that does not parse names
    # nothing here.
    # @rbs text: String
    #: (String) -> Array[Reference]
    def self.references(text)
      result = Prism.parse(text)
      return [] unless result.success?

      referrer = Referrer.new
      result.value.accept(referrer)
      referrer.found.uniq
    end

    # The names the text calls on `tag`, as in `tag.lexxy_prompt`. Action
    # View's tag builder answers any name with an element of that name, so
    # a custom element is a method no signature can list in advance.
    # @rbs text: String
    #: (String) -> Array[String]
    def self.tags(text)
      return [] unless text.include?("tag.")

      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[String]
      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        if node.is_a?(Prism::CallNode) && (builder = node.receiver).is_a?(Prism::CallNode) &&
           builder.name == :tag && builder.receiver.nil? && builder.arguments.nil? && builder.block.nil? && node.name.match?(/\A[a-z_][a-z0-9_]*\z/)
          found << node.name.to_s
        end
        queue.concat(node.compact_child_nodes)
      end
      found.uniq.sort
    end

    # The lines of the defs the text writes inside a block, which Ruby may
    # run more than once, or never, and so whose method no one body
    # settles. A text that does not parse has none here. once names the
    # calls whose block the caller knows runs once, as "Module#name": a
    # call of name with no receiver and no arguments, written in the body
    # of a module that extends Module, such as ActiveSupport::Concern's
    # `class_methods do`. The defs written straight in such a block are
    # not in a block here; a block inside it still is.
    # @rbs text: String
    # @rbs once: Array[String]
    #: (String, ?once: Array[String]) -> Array[Integer]
    def self.block_defs(text, once: [])
      return [] unless text.include?("def ")

      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[Integer]
      # A block is a grandchild of its module, through the body and the
      # call, so the walk keeps the blocks that run once as it meets them.
      runs_once = Set.new.compare_by_identity #: Set[Prism::Node]
      queue = [[result.value, false]] #: Array[[Prism::Node, bool]]
      while (pair = queue.pop)
        node, in_block = pair
        found << node.location.start_line if in_block && node.is_a?(Prism::DefNode)
        runs_once.merge(once_blocks(node, once))
        node.compact_child_nodes.each do |child|
          inside = in_block || (child.is_a?(Prism::BlockNode) && !runs_once.include?(child))
          queue << [child, inside]
        end
      end
      found.sort
    end

    # The blocks of the calls once names, written in the body of the
    # module node.
    # @rbs node: Prism::Node
    # @rbs once: Array[String]
    #: (Prism::Node, Array[String]) -> Array[Prism::Node]
    def self.once_blocks(node, once)
      return [] if once.empty? || !node.is_a?(Prism::ModuleNode)

      body = node.body
      statements = body.is_a?(Prism::StatementsNode) ? body.body : [] #: Array[Prism::Node]
      extended = statements.flat_map do |statement|
        next [] unless statement.is_a?(Prism::CallNode) && statement.receiver.nil? && statement.name == :extend

        (statement.arguments&.arguments || []).filter_map { written(_1)&.delete_prefix("::") }
      end
      names = once.filter_map do |call|
        owner, name = call.split("#", 2)
        name if extended.include?(owner)
      end
      statements.filter_map do |statement|
        next unless statement.is_a?(Prism::CallNode) && statement.receiver.nil? && statement.arguments.nil?
        next unless names.include?(statement.name.to_s)

        block = statement.block
        block if block.is_a?(Prism::BlockNode)
      end
    end

    # Only a statement at the top level runs as the spec loads. Keep
    # the line of a computed name so the report can explain the omission.
    # @rbs text: String
    #: (String) -> Array[[String, String?, Integer]]
    def self.custom_matchers(text)
      return [] unless text.include?("Matchers")

      parsed = Prism.parse(text)
      return [] unless parsed.success?

      parsed.value.statements.body.filter_map do |node|
        next unless node.is_a?(Prism::CallNode) && %i[define define_negated_matcher].include?(node.name)
        next unless ["RSpec::Matchers", "::RSpec::Matchers"].include?(node.receiver&.slice)

        arguments = node.arguments&.arguments || []
        direct = node.name == :define
        next unless direct ? arguments.one? && node.block.is_a?(Prism::BlockNode) : arguments.size == 2

        first = arguments.first
        name = first.unescaped if first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
        [direct ? "custom_matchers" : "negated_matchers", name, node.location.start_line]
      end
    end

    # The names the text calls with no receiver that start with be_ or
    # have_, as `expect(user).to be_admin`. RSpec's matchers answer such a
    # name in method_missing with a matcher that calls the predicate
    # admin? or has_<name>? on the value, so no signature can list them in
    # advance.
    # @rbs text: String
    #: (String) -> Array[String]
    def self.matchers(text)
      return [] unless text.match?(/\b(?:be|have)_/)

      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[String]
      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        found << node.name.to_s if node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name.match?(/\A(?:be|have)_[a-z0-9_]+\z/)
        queue.concat(node.compact_child_nodes)
      end
      found.uniq.sort
    end

    # Which of the methods named the text calls, on any receiver: by name,
    # or through `send`, `public_send`, `__send__`, or `method` with the
    # name as a literal. A call with a computed name is not seen. A type of a
    # library's reader of a variable holds while only the library's own
    # code calls the public methods that write it, so a call of the app's
    # takes it away.
    # @rbs text: String
    # @rbs names: Array[String]
    # @rbs bare_outside: bool
    #: (String, Array[String], ?bare_outside: bool) -> Array[String]
    def self.calls(text, names, bare_outside: true)
      wanted = names.select { text.include?(_1.delete_suffix("=")) }
      return [] if wanted.empty?

      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[String]
      queue = [[result.value, false, false]] #: Array[[Prism::Node, bool, bool]]
      while (entry = queue.pop)
        node, inside, blocked = entry
        if node.is_a?(Prism::CallNode)
          # bare_outside false leaves out a call with no receiver written
          # outside every class and module body, whose self is not an
          # object of a library's class where a test runs it.
          found << node.name.to_s if bare_outside || inside || node.receiver
          first = node.arguments&.arguments&.first
          if %i[send public_send __send__ method].include?(node.name) && (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode))
            found << first.unescaped
          end
        end
        within = inside || node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::SingletonClassNode) ||
                 (node.is_a?(Prism::DefNode) && !blocked) || (node.is_a?(Prism::CallNode) && other_self?(node))
        node.compact_child_nodes.each { queue << [_1, within, blocked || node.is_a?(Prism::BlockNode)] }
      end
      wanted & found
    end

    # Whether the call runs its block with a self the test does not give,
    # so a call with no receiver in it may reach a record: one that runs
    # it on another object (instance_eval and its kin), one that makes a
    # class or module of it, and a FactoryBot definition, whose attribute
    # blocks and callbacks hand a name they do not answer on to the
    # record they build. A def outside every block is a method of Object,
    # which a record answers too.
    # @rbs node: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def self.other_self?(node)
      return false unless node.block
      return true if OTHER_SELF.include?(node.name)

      receiver = node.receiver&.slice&.delete_prefix("::")
      (%w[Class Module Struct].include?(receiver) && node.name == :new) || (receiver == "Data" && node.name == :define) ||
        (receiver == "FactoryBot" && %i[define modify].include?(node.name))
    end

    # The calls whose block runs on the object they are called on, or on
    # their argument, as self.
    OTHER_SELF = %i[instance_eval instance_exec class_eval class_exec module_eval module_exec define_method define_singleton_method].freeze #: Array[Symbol]

    # What each module the text opens can call on its self: every name its
    # body calls, writes through a call, defines, or spells as a symbol,
    # on any receiver, keyed by the module's name as written in its
    # nesting. A module whose body passes a name it does not spell to
    # `send`, `public_send`, `__send__`, `method`, `public_method`,
    # `respond_to?`, `try`, or `try!` gets nil: it may call any name. A
    # model's record methods that no module of the model's own calls need
    # not sit on the interface the module takes as self, so the model can
    # declare them on itself, where a call reaches their def.
    # @rbs text: String
    #: (String) -> Hash[String, Array[String]?]
    def self.module_calls(text)
      return {} unless text.include?("module ")

      result = Prism.parse(text)
      return {} unless result.success?

      found = {} #: Hash[String, Array[String]?]
      queue = [[result.value, []]] #: Array[[Prism::Node, Array[String]]]
      while (pair = queue.pop)
        node, nesting = pair
        if node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
          inner = [*nesting, node.constant_path.slice.delete_prefix("::")]
          if node.is_a?(Prism::ModuleNode)
            name = inner.join("::")
            before = found.fetch(name, [])
            names = called(node)
            found[name] = before && names && (before + names).uniq
          end
          node.compact_child_nodes.each { queue << [_1, inner] }
        else
          node.compact_child_nodes.each { queue << [_1, nesting] }
        end
      end
      found
    end

    # The calls whose first argument names the method they reach.
    COMPUTED = %i[send public_send __send__ method public_method respond_to? try try!].freeze #: Array[Symbol]

    # The names a node's subtree calls, writes through a call, defines, or
    # spells as a symbol, or nil when it sends a name it does not spell.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> Array[String]?
    def self.called(node)
      found = [] #: Array[String]
      queue = [node] #: Array[Prism::Node]
      while (current = queue.pop)
        case current
        when Prism::CallNode
          found << current.name.to_s
          if COMPUTED.include?(current.name)
            first = current.arguments&.arguments&.first
            case first
            when Prism::SymbolNode, Prism::StringNode then found << first.unescaped
            when nil then nil
            else return nil
            end
          end
        when Prism::CallOperatorWriteNode, Prism::CallOrWriteNode, Prism::CallAndWriteNode
          found << current.read_name.to_s << current.write_name.to_s
        when Prism::DefNode then found << current.name.to_s
        when Prism::SymbolNode then found << current.unescaped
        end
        queue.concat(current.compact_child_nodes)
      end
      found.uniq
    end

    # Where the text writes the instance variables named, as `writes`
    # sees them, each with the plain class whose own object the write is
    # on, or nil. A write is on a plain class's object when it sits in
    # the body of a class statement, or in a def there, and on self: not
    # in a module, not at the top, not in `class << self`, and not in a
    # block of an `_eval` or `_exec` call, which can change self. A
    # write of `instance_variable_set` with a receiver is on that
    # receiver, so it has none. A class is plain in the text when its
    # statements name no superclass but Object, and its body calls no
    # include, extend, or prepend; `plain` says which classes some text
    # makes not plain. A library's object that a reader of the variable
    # belongs to can only be an instance of a class that is not plain, so
    # a write on a plain class's object leaves the variable to the
    # library.
    # @rbs text: String
    # @rbs names: Array[String]
    #: (String, Array[String]) -> Array[[String, String?]]
    def self.writes_on(text, names)
      wanted = names.select { text.include?(_1) }
      return [] if wanted.empty?

      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[[String, String?]]
      queue = [[result.value, nil]] #: Array[[Prism::Node, String?]]
      nesting = {} #: Hash[Prism::Node, Array[String]]
      nesting[result.value] = []
      while (pair = queue.pop)
        node, owner = pair
        around = nesting.fetch(node)
        case node
        when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode,
             Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode
          found << [node.name.to_s, owner] if wanted.include?(node.name.to_s)
        when Prism::CallNode
          first = node.arguments&.arguments&.first
          if node.name == :instance_variable_set && (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)) && wanted.include?(first.unescaped)
            found << [first.unescaped, node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode) ? owner : nil]
          end
        end
        inner, inner_nesting = within(node, owner, around)
        node.compact_child_nodes.each do |child|
          nesting[child] = inner_nesting
          queue << [child, inner]
        end
      end
      found
    end

    # The names that reach a method by another method: a send, a Method, a
    # Proc of a name, or an eval of code. A call of one of them by a literal
    # name forwards whatever name it is handed, so it counts as a name the
    # text does not give.
    FORWARDERS = %w[send public_send __send__ method public_method instance_method public_instance_method singleton_method to_proc
                    instance_eval instance_exec class_eval class_exec module_eval module_exec eval].freeze #: Array[String]

    # The writes of an instance variable that the checker does not see, or
    # sees on the wrong object, each with the variable's name, or nil when
    # the text does not give it, and its line:
    # - instance_variable_set writes on whatever object it is called on, and
    #   a send of its name, a Method or Proc of it, or a send, Method, or
    #   Proc whose name the text does not give (a send with three arguments
    #   or a splat, as instance_variable_set needs) can be one;
    # - a block of instance_eval, instance_exec, and the class and module
    #   forms runs with another self, which the checker does not follow;
    # - a string that an eval runs, read as Ruby when it is a literal.
    # @rbs text: String
    #: (String) -> Array[[String?, Integer]]
    def self.variable_sets(text)
      result = Prism.parse(text)
      return [] unless result.success?

      own = own_variable_sets_in(result.value).to_set { _1[3] }
      variable_sets_in(result.value, own)
    end

    # The calls of instance_variable_set with a literal name on self (or
    # no receiver) written in an instance method of a class, outside any
    # block, each with the class, the variable, the line, and the call's
    # offset. Such a call writes on an object of the class or a subclass,
    # so it reaches the class's family alone; a block may run with another
    # self, and a module's def with any class's.
    # @rbs text: String
    #: (String) -> Array[[String, String, Integer, Integer]]
    def self.own_variable_sets(text)
      result = Prism.parse(text)
      return [] unless result.success?

      own_variable_sets_in(result.value)
    end

    # Only a class statement at the top of the text with a plain name is
    # sure to name the class it opens: a name in a module, or a path, may
    # resolve elsewhere. The caller drops a class a constant write names.
    # @rbs tree: Prism::Node
    #: (Prism::Node) -> Array[[String, String, Integer, Integer]]
    def self.own_variable_sets_in(tree)
      statements = tree.is_a?(Prism::ProgramNode) ? tree.statements.body : [] #: Array[Prism::Node]
      statements.flat_map do |node|
        path = node.is_a?(Prism::ClassNode) ? node.constant_path : nil
        body = node.is_a?(Prism::ClassNode) ? node.body : nil
        next [] unless path.is_a?(Prism::ConstantReadNode) && body

        body.compact_child_nodes.flat_map do |child|
          next [] unless child.is_a?(Prism::DefNode) && child.receiver.nil?

          own_calls(child).map { |call, variable| ["::#{path.name}", variable, call.location.start_line, call.location.start_offset] }
        end
      end
    end

    # The methods whose new name may write a constant the text does not
    # name, or run code that may.
    ALIASED_RUNNERS = %w[const_set send public_send __send__ eval class_eval module_eval instance_eval instance_exec class_exec module_exec
                         const_get load require require_relative autoload method instance_method public_method public_instance_method
                         singleton_method define_method alias_method].freeze #: Array[String]

    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> String?
    def self.literal_name(node)
      node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode) ? node.unescaped : nil
    end

    # Classes that turn a string into code that runs, as an eval does.
    STRING_RUNNERS = %w[InstructionSequence ERB Erubi RubyVM].freeze #: Array[String]

    # The last segment of each constant a text writes, by assignment or by
    # const_set, or nil where the text may write a constant it does not
    # name: a computed const_set, a string that runs as code, or a file
    # named at run time.
    # A class a constant write names may be another class's object.
    # @rbs text: String
    #: (String) -> Array[String?]
    def self.constant_writes(text)
      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[String?]
      nodes = [result.value] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        case node
        when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantOperatorWriteNode, Prism::ConstantAndWriteNode
          found << node.name.to_s
        when Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathOperatorWriteNode, Prism::ConstantPathAndWriteNode
          found << node.target.name&.to_s
        when Prism::ConstantTargetNode then found << node.name.to_s
        when Prism::ConstantPathTargetNode then found << node.name&.to_s
        when Prism::AliasMethodNode
          # A new name for a runner calls it where the text does not name it.
          old = node.old_name
          name = old.is_a?(Prism::SymbolNode) ? old.unescaped : nil
          found << nil if name.nil? || ALIASED_RUNNERS.include?(name)
        when Prism::ConstantReadNode, Prism::ConstantPathNode
          # A compiler that runs a string (an instruction sequence, an ERB
          # template) may write any constant, as an eval does.
          found << nil if STRING_RUNNERS.include?(node.name.to_s)
        when Prism::CallNode
          if %i[load require require_relative autoload].include?(node.name) && node.receiver.nil?
            # A file named at run time is code the text does not hold.
            arguments = node.arguments&.arguments || []
            found << nil unless arguments.all? { |argument| argument.is_a?(Prism::SymbolNode) || argument.is_a?(Prism::StringNode) }
          elsif node.name == :const_get
            # const_get reaches a string runner without naming it as a constant.
            first = node.arguments&.arguments&.first
            name = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
            found << nil if name.nil? || STRING_RUNNERS.any? { |runner| name.split("::").include?(runner) }
          elsif node.name == :alias_method || (%i[send public_send __send__].include?(node.name) && literal_name(node.arguments&.arguments&.first) == "alias_method")
            arguments = node.arguments&.arguments || []
            arguments = arguments.drop(1) unless node.name == :alias_method
            name = literal_name(arguments[1])
            found << nil if name.nil? || ALIASED_RUNNERS.include?(name)
          elsif %i[const_set send public_send __send__].include?(node.name)
            first = node.arguments&.arguments&.first
            name = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
            if node.name == :const_set
              found << name
            elsif name.nil? || ALIASED_RUNNERS.include?(name)
              found << nil
            end
          elsif %i[eval class_eval module_eval instance_eval].include?(node.name) && node.arguments
            # A string an eval runs may write any constant.
            found << nil
          elsif %i[method public_method instance_method public_instance_method singleton_method to_proc].include?(node.name)
            # A Method or Proc of const_set, or of a name the text does not
            # give, may write any constant.
            first = node.name == :to_proc ? node.receiver : node.arguments&.arguments&.first
            name = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
            found << nil if (first || node.name == :to_proc) && (name.nil? || ALIASED_RUNNERS.include?(name))
          end
        end
      end
      found
    end

    # @rbs definition: Prism::DefNode
    #: (Prism::DefNode) -> Array[[Prism::CallNode, String]]
    def self.own_calls(definition)
      found = [] #: Array[[Prism::CallNode, String]]
      nodes = [definition.parameters, definition.body].compact #: Array[Prism::Node]
      nodes.each do |node|
        next if node.is_a?(Prism::BlockNode) || node.is_a?(Prism::LambdaNode) || node.is_a?(Prism::DefNode) || node.is_a?(Prism::ClassNode) ||
                node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::SingletonClassNode)

        if node.is_a?(Prism::CallNode) && node.name == :instance_variable_set && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
          first = node.arguments&.arguments&.first
          found << [node, first.unescaped] if first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)
        end
        nodes.concat(node.compact_child_nodes)
      end
      found
    end

    # own holds the offsets of the calls own_variable_sets gives, which
    # reach one family and are left to it.
    # @rbs tree: Prism::Node
    # @rbs own: Set[Integer]
    #: (Prism::Node, ?Set[Integer]) -> Array[[String?, Integer]]
    def self.variable_sets_in(tree, own = Set.new)
      literal = ->(node) { node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode) ? node.unescaped : nil } #: ^(Prism::Node?) -> String?
      found = [] #: Array[[String?, Integer]]
      named = Set.new #: Set[Prism::Node]
      quiet = Set.new #: Set[Prism::Node]
      nodes = [tree] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        # A loader that revives an object from data sets its variables to
        # whatever the data holds, with no write the checker sees, on any
        # class it may build. Only the listed calls that build plain data
        # are quiet; any other reference to a loader may be one.
        found << [nil, node.location.start_line] if revives?(node, quiet)
        # The name as a value reaches the method without a send:
        # `:instance_variable_set.to_proc.call(box, :@x, 1)`, `&:send`.
        value = literal.(node)
        found << [nil, node.location.start_line] if value == "instance_variable_set" && !named.include?(node)
        if node.is_a?(Prism::BlockArgumentNode) && FORWARDERS.include?(literal.(node.expression).to_s)
          found << [nil, node.location.start_line]
        end
        # Any block or lambda may run with another self: define_method,
        # instance_exec, or a callee that hands it to either.
        found.concat(ivar_writes(node)) if node.is_a?(Prism::BlockNode) || node.is_a?(Prism::LambdaNode)
        next unless node.is_a?(Prism::CallNode)

        args = node.arguments&.arguments || []
        line = node.location.start_line
        splat = args.any? { _1.is_a?(Prism::SplatNode) }
        first = args.first
        named << first if first
        name = literal.(first)
        case node.name
        when :instance_variable_set
          found << [name, line] unless own.include?(node.location.start_offset)
        when :binding
          # A binding hands self to code the text does not show, such as a
          # template that ERB runs.
          found << [nil, line] if args.empty?
        when :attr_writer, :attr_accessor, :attr
          found.concat(attribute_names(args, line)) unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
        when :to_proc
          receiver = node.receiver
          found << [nil, line] unless receiver.is_a?(Prism::SymbolNode) && !FORWARDERS.include?(receiver.unescaped)
        when :send, :public_send, :__send__
          if name == "instance_variable_set"
            found << [literal.(args[1]), line]
          elsif name && ATTRIBUTE_WRITERS.include?(Literal.symbol(name))
            found.concat(attribute_names(args.drop(1), line))
          elsif name ? FORWARDERS.include?(name) : (args.size >= 3 || splat)
            found << [nil, line]
          end
        when :method, :public_method, :instance_method, :public_instance_method, :singleton_method
          found << [nil, line] if first && (name.nil? || name == "instance_variable_set" || FORWARDERS.include?(name))
        when :instance_eval, :instance_exec, :class_eval, :class_exec, :module_eval, :module_exec, :eval
          block = node.block
          if block && !block.is_a?(Prism::BlockNode)
            found << [nil, line]
          end
          if first && !%i[instance_exec class_exec module_exec].include?(node.name)
            code = first.is_a?(Prism::StringNode) ? Prism.parse(first.unescaped) : nil
            if code&.success?
              found.concat((ivar_writes(code.value) + variable_sets_in(code.value)).map { [_1[0], line] })
            else
              found << [nil, line]
            end
          end
        end
      end
      found
    end

    # The libraries that revive objects from data. Marshal, Oj, and Ox
    # build any class from their data.
    REVIVERS = %w[Marshal Oj Ox].to_set.freeze #: Set[String]

    # YAML builds only plain data through these calls, unless a keyword
    # below names classes to build. JSON revives only a class that defines
    # json_create, a hook below, so it is not listed.
    PLAIN_LOADS = {
      "YAML" => %i[load safe_load load_file safe_load_file dump safe_dump dump_stream parse parse_file],
      "Psych" => %i[load safe_load load_file safe_load_file dump safe_dump dump_stream parse parse_file]
    }.freeze #: Hash[String, Array[Symbol]]

    # The keyword that lets YAML build a class of the app.
    BUILDING = %i[permitted_classes].to_set.freeze #: Set[Symbol]

    # The hooks a loader calls on the object it revives; a class that
    # defines one is revived somewhere, possibly outside the texts.
    REVIVE_HOOKS = %i[init_with marshal_load _load revive yaml_initialize json_create].to_set.freeze #: Set[Symbol]

    # Whether the node may revive an object. A call on YAML or Psych
    # in PLAIN_LOADS with no keyword in BUILDING marks its receiver quiet;
    # any other reference to them, as `coder: YAML`, may hand them data
    # that names a class. A name of a loader as a value may reach one by
    # const_get.
    # @rbs node: Prism::Node
    # @rbs quiet: Set[Prism::Node]
    #: (Prism::Node, Set[Prism::Node]) -> bool
    def self.revives?(node, quiet)
      case node
      when Prism::CallNode
        receiver = node.receiver
        if receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode)
          plain = PLAIN_LOADS[receiver.name.to_s]
          keywords = [] #: Array[Prism::Node]
          (node.arguments&.arguments || []).each { keywords.concat(_1.elements) if _1.is_a?(Prism::KeywordHashNode) }
          building = keywords.any? { !_1.is_a?(Prism::AssocNode) || !_1.key.is_a?(Prism::SymbolNode) || BUILDING.include?(Literal.symbol(_1.key.unescaped)) }
          quiet << receiver if plain&.include?(node.name) && !building
        end
        false
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        name = node.name.to_s
        REVIVERS.include?(name) || (PLAIN_LOADS.key?(name) && !quiet.include?(node))
      when Prism::DefNode
        REVIVE_HOOKS.include?(node.name)
      when Prism::SymbolNode, Prism::StringNode
        text = node.unescaped
        REVIVERS.include?(text) || PLAIN_LOADS.key?(text) || REVIVE_HOOKS.include?(Literal.symbol(text))
      else
        false
      end
    end

    # Each instance variable a tree writes, with its line.
    # @rbs tree: Prism::Node
    #: (Prism::Node) -> Array[[String?, Integer]]
    def self.ivar_writes(tree)
      found = [] #: Array[[String?, Integer]]
      nodes = [tree] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        case node
        when Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode,
             Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode
          found << [node.name.to_s, node.location.start_line]
        when Prism::CallNode
          # An attribute writer made here is made on another self.
          if ATTRIBUTE_WRITERS.include?(node.name) && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
            found.concat(attribute_names(node.arguments&.arguments || [], node.location.start_line))
          end
        end
      end
      found
    end

    ATTRIBUTE_WRITERS = %i[attr_writer attr_accessor attr].freeze #: Array[Symbol]

    # The variables of the writers an attribute macro makes: each literal
    # name's, or any variable (nil) for a name the text does not give.
    # @rbs args: Array[Prism::Node]
    # @rbs line: Integer
    #: (Array[Prism::Node], Integer) -> Array[[String?, Integer]]
    def self.attribute_names(args, line)
      args.map do |arg|
        name = arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode) ? arg.unescaped : nil
        [name && "@#{name}", line]
      end
    end

    MIXERS = %i[include extend prepend].freeze #: Array[Symbol]
    TRANSPLANTS = %i[instance_method public_instance_method].freeze #: Array[Symbol]
    HOOKED = %i[append_features prepend_features extend_object].freeze #: Array[Symbol]

    # The modules whose methods may run on an object of a class no static
    # mixin names, each as written, or nil when the text does not give the
    # module, with its line: an include, extend, or prepend on another
    # receiver, in a def or a block, by send, or in a string an eval runs
    # (a statement of a class or module body is the static one Outline
    # reads), and a method taken out of a module (instance_method, then
    # bind, bind_call, or define_method with it; unbind of any method).
    # @rbs text: String
    #: (String) -> Array[[String?, Integer]]
    def self.dynamic_mixins(text)
      result = Prism.parse(text)
      return [] unless result.success?

      dynamic_mixins_in(result.value, false)
    end

    # @rbs tree: Prism::Node
    # @rbs nested: bool
    #: (Prism::Node, bool) -> Array[[String?, Integer]]
    def self.dynamic_mixins_in(tree, nested)
      found = [] #: Array[[String?, Integer]]
      modules = ->(args, line) { args.each { found << [_1.is_a?(Prism::ConstantReadNode) || _1.is_a?(Prism::ConstantPathNode) ? written(_1) : nil, line] } } #: ^(Array[Prism::Node], Integer) -> void
      bodies = Set.new #: Set[Prism::Node]
      queue = [[tree, false]] #: Array[[Prism::Node, bool]]
      while (pair = queue.shift)
        node, statement = pair
        inside = nested || !statement
        if node.is_a?(Prism::CallNode)
          args = node.arguments&.arguments || []
          line = node.location.start_line
          first = args.first
          name = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? Literal.symbol(first.unescaped) : nil
          receiver = node.receiver
          on_self = receiver.nil? || receiver.is_a?(Prism::SelfNode)
          if MIXERS.include?(node.name) && (inside || !on_self || node.name == :prepend)
            # A prepend is read as no static mixin.
            modules.(args, line)
          elsif MIXERS.include?(node.name) && args.any? { !_1.is_a?(Prism::ConstantReadNode) && !_1.is_a?(Prism::ConstantPathNode) }
            # A statement that mixes in what the text does not name, as
            # `include(*list)` or `include const_get(:N)`, may be any module.
            found << [nil, line]
          elsif TRANSPLANTS.include?(node.name)
            found << [receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode) ? written(receiver) : nil, line]
          elsif HOOKED.include?(node.name)
            # The hooks that include, prepend, and extend call mix in their
            # receiver; import_methods copies its arguments into a refinement.
            found << [receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode) ? written(receiver) : nil, line]
          elsif node.name == :import_methods
            modules.(args, line)
          elsif node.name == :unbind
            found << [nil, line]
          elsif %i[send public_send __send__].include?(node.name)
            if HOOKED.include?(name)
              found << [receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode) ? written(receiver) : nil, line]
            elsif name.nil? || MIXERS.include?(name) || name == :import_methods
              modules.(args.drop(1), line)
            elsif TRANSPLANTS.include?(name) || name == :unbind
              found << [nil, line]
            end
          elsif %i[instance_eval class_eval module_eval eval].include?(node.name) && first
            code = first.is_a?(Prism::StringNode) ? Prism.parse(first.unescaped) : nil
            code&.success? ? found.concat(dynamic_mixins_in(code.value, true).map { [_1[0], line] }) : found << [nil, line]
          end
        end
        # Only a statement of a class or module body is static.
        if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
          body = node.body
          bodies << body if body
        end
        node.compact_child_nodes.each { queue << [_1, bodies.include?(node)] }
      end
      found
    end

    # The lines where the text writes an instance variable with a value
    # that reads the same variable, such as `@rows = @rows.where(...)` or
    # `@count += 1`, each with the variable's name. The checker types
    # such a value from the variable's own declaration, so a round that
    # has not declared the variable yet sees it untyped. A read inside a
    # def, a class, or a module in the value runs on another self, so it
    # does not count.
    # @rbs text: String
    #: (String) -> Array[[Integer, String]]
    def self.self_writes(text)
      pairs = variable_reads(text).filter_map { |line, written, read| [line, written] if written == read } #: Array[[Integer, String]]
      pairs.uniq.sort
    end

    # Each write of an instance variable with the variables its value
    # reads on the same self, by line: the line, the variable written, and
    # one variable read. `@count += 1` reads the variable it writes. The
    # rounds of types from bodies read a cycle of variables from these.
    # @rbs text: String
    #: (String) -> Array[[Integer, String, String]]
    def self.variable_reads(text)
      return [] unless text.include?("@")

      result = Prism.parse(text)
      return [] unless result.success?

      found = [] #: Array[[Integer, String, String]]
      queue = [result.value] #: Array[Prism::Node]
      while (node = queue.pop)
        case node
        when Prism::InstanceVariableOperatorWriteNode
          line = node.location.start_line
          found << [line, node.name.to_s, node.name.to_s]
          read_variables(node.value).each { found << [line, node.name.to_s, _1] }
        when Prism::InstanceVariableWriteNode
          line = node.location.start_line
          read_variables(node.value).each { found << [line, node.name.to_s, _1] }
        end
        queue.concat(node.compact_child_nodes)
      end
      found.uniq.sort
    end

    # The instance variables a value reads on the same self.
    # @rbs value: Prism::Node
    #: (Prism::Node) -> Array[String]
    def self.read_variables(value)
      names = [] #: Array[String]
      queue = [value] #: Array[Prism::Node]
      while (node = queue.pop)
        case node
        when Prism::InstanceVariableReadNode then names << node.name.to_s
        when Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode then next
        end
        queue.concat(node.compact_child_nodes)
      end
      names.uniq
    end

    # The self that a node's children run on, as writes_on reads it, and
    # the names of the classes and modules around them.
    # @rbs node: Prism::Node
    # @rbs owner: String?
    # @rbs around: Array[String]
    #: (Prism::Node, String?, Array[String]) -> [String?, Array[String]]
    def self.within(node, owner, around)
      case node
      when Prism::ClassNode
        name = [*around, node.constant_path.slice.delete_prefix("::")].join("::")
        [name, [*around, node.constant_path.slice.delete_prefix("::")]]
      when Prism::ModuleNode
        [nil, [*around, node.constant_path.slice.delete_prefix("::")]]
      when Prism::SingletonClassNode
        [nil, around]
      when Prism::CallNode
        # A block of Class.new or Struct.new runs on the class it makes.
        made = node.name == :new && %w[Class Module Struct Data].include?(node.receiver&.slice.to_s.delete_prefix("::"))
        node.name.end_with?("_eval", "_exec") || made ? [nil, around] : [owner, around]
      else
        [owner, around]
      end
    end

    # The last names of the classes that the text makes not plain: one
    # whose class statement names a superclass other than Object, one
    # whose body or defs call include, extend, or prepend, one that a class
    # statement or `Class.new` names as its superclass, and one that the
    # text calls include, extend, prepend, or an `_eval` or `_exec`
    # method on, or `send` and its kin, since those can mix a module in.
    # A last name stands for every class of that name, which may make a
    # plain class look mixed, never the other way.
    # @rbs text: String
    #: (String) -> Array[String]
    def self.mixed(text)
      result = Prism.parse(text)
      return [] unless result.success?

      last = ->(node) { node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode) ? node.slice.split("::").last : nil }
      found = [] #: Array[String]
      queue = [[result.value, nil]] #: Array[[Prism::Node, String?]]
      while (pair = queue.pop)
        node, body_of = pair
        inner = body_of
        case node
        when Prism::ClassNode
          name = node.constant_path.slice.split("::").last.to_s
          if (parent = node.superclass) && !%w[Object ::Object BasicObject ::BasicObject].include?(parent.slice)
            found << name
            (named = last.(parent)) && found << named
          end
          inner = name
        when Prism::ModuleNode
          inner = nil
        when Prism::CallNode
          mixing = %i[include extend prepend].include?(node.name)
          found << body_of if mixing && body_of && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
          if (mixing || node.name.end_with?("_eval", "_exec") || %i[send public_send __send__].include?(node.name)) && (named = last.(node.receiver))
            found << named
          end
          if node.name == :new && last.(node.receiver) == "Class" && (named = last.(node.arguments&.arguments&.first))
            found << named
          end
        end
        node.compact_child_nodes.each { queue << [_1, inner] }
      end
      found.uniq.sort
    end

    # Any class: what Outline.prepended gives where the text may prepend a
    # module to a class it does not name.
    ANY_CLASS = "*"

    # The last names of the classes and modules the text may prepend a
    # module to: one whose class body calls prepend with no receiver, on
    # self, or on its singleton class, including in `class << self`, a
    # module whose own body does, and one the text calls prepend, an
    # `_eval` or `_exec` method, or `send` and its kin on. A prepend with
    # another receiver, as `base.prepend(M)` in an `included` hook, or
    # with none in a def or a block of a module, as a concern's
    # `included do prepend M end`, reaches whichever class runs it, so
    # the text gives ANY_CLASS, and so does a send of `prepend` to
    # another receiver. An alias in such a class copies the method that
    # Ruby finds first, which may be the prepended module's, so its own
    # def does not settle what it returns. A last name stands for every
    # class of that name.
    # @rbs text: String
    #: (String) -> Array[String]
    def self.prepended(text)
      return [] unless text.include?("prepend") || text.match?(/_eval|_exec|send/)

      result = Prism.parse(text)
      return [] unless result.success?

      last = ->(node) { node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode) ? node.slice.split("::").last : nil }
      sends = %i[send public_send __send__]
      found = [] #: Array[String]
      # Each node with the class or module body it is in, whether that is
      # a module, and whether a def or a block lies between them.
      queue = [[result.value, nil, false, false]] #: Array[[Prism::Node, String?, bool, bool]]
      while (entry = queue.pop)
        node, body_of, in_module, nested = entry
        inner_body = body_of #: String?
        inner_module = in_module #: bool
        inner_nested = nested #: bool
        case node
        when Prism::ClassNode, Prism::ModuleNode
          inner_body = node.constant_path.slice.split("::").last.to_s
          inner_module = node.is_a?(Prism::ModuleNode)
          inner_nested = false
        when Prism::DefNode, Prism::BlockNode, Prism::LambdaNode then inner_nested = true
        when Prism::CallNode
          receiver = node.receiver
          own = receiver.nil? || receiver.is_a?(Prism::SelfNode) ||
                (receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && (receiver.receiver.nil? || receiver.receiver.is_a?(Prism::SelfNode)))
          named = last.(receiver)
          sent = sends.include?(node.name) && (first = node.arguments&.arguments&.first) &&
                 (first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)) && first.unescaped == "prepend"
          if node.name == :prepend || sent
            found << (if named then named
                      elsif own && body_of && !(in_module && nested) then body_of
                      else ANY_CLASS
                      end)
          elsif named && (node.name.end_with?("_eval", "_exec") || sends.include?(node.name))
            found << named
          end
        end
        node.compact_child_nodes.each { queue << [_1, inner_body, inner_module, inner_nested] }
      end
      found.uniq.sort
    end

    # The modules a statement at the top of the text mixes into a class or
    # module named as a constant, as `Shop::Order.include Shop::Export`
    # does: each as the name the receiver is written with, `include` or
    # `extend`, and the module. A gem can mix a module in this way from
    # the file that defines the module, so the class's own file never
    # says it. Only the top of the text counts, where a written name is
    # looked up from the top and settles which class it is; a statement
    # in a body or a block may not run, or may name another class.
    # @rbs text: String
    #: (String) -> Array[[String, String, Reference]]
    def self.mixed_at_top(text)
      return [] unless text.include?("include") || text.include?("extend")

      result = Prism.parse(text)
      return [] unless result.success?

      result.value.statements.body.flat_map do |node|
        next [] unless node.is_a?(Prism::CallNode) && (target = node.receiver && written(node.receiver))

        how, arguments = if %i[include extend].include?(node.name)
                           [node.name.to_s, node.arguments&.arguments || []]
                         elsif %i[send __send__].include?(node.name) && (first = node.arguments&.arguments&.first).is_a?(Prism::SymbolNode) &&
                               %w[include extend].include?(first.unescaped)
                           [first.unescaped, node.arguments&.arguments&.drop(1) || []]
                         end
        next [] unless how && arguments

        # Ruby mixes the last argument in first, so `include A, B` puts A
        # before B among the ancestors, as Reader#mix keeps them.
        arguments.reverse.filter_map do |argument|
          path = written(argument) or next
          found = [target.delete_prefix("::"), how.to_s, Reference.new(path: path, nesting: [])] #: [String, String, Reference]
          found
        end
      end
    end

    # Walks a whole tree for the constants it names, keeping the nesting.
    class Referrer < Prism::Visitor
      # @rbs @nesting: Array[String]

      attr_reader :found #: Array[Reference]

      def initialize #: void
        super
        @found = []
        @nesting = [] #: Array[String]
      end

      # @rbs node: Prism::ClassNode
      #: (Prism::ClassNode) -> void
      def visit_class_node(node)
        node.superclass&.accept(self)
        within(node.constant_path) { node.body&.accept(self) }
      end

      # @rbs node: Prism::ModuleNode
      #: (Prism::ModuleNode) -> void
      def visit_module_node(node)
        within(node.constant_path) { node.body&.accept(self) }
      end

      # @rbs node: Prism::ConstantReadNode
      #: (Prism::ConstantReadNode) -> void
      def visit_constant_read_node(node)
        @found << Reference.new(path: node.name.to_s, nesting: @nesting.dup)
      end

      # A call such as `ActiveRecord::Migration[8.0]` names the class it
      # gives, which the booted app answers, as a superclass needs.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> void
      def visit_call_node(node)
        path = Outline.indexed(node)
        @found << Reference.new(path: path, nesting: @nesting.dup) if path
        super
      end

      # A path whose parent is not a constant, such as foo::Bar, names
      # nothing settled; its parent is still walked.
      # @rbs node: Prism::ConstantPathNode
      #: (Prism::ConstantPathNode) -> void
      def visit_constant_path_node(node)
        path = Outline.written(node)
        return super unless path

        @found << Reference.new(path: path, nesting: @nesting.dup)
      end

      private

      # @rbs path: Prism::Node
      # @rbs &block: () -> void
      #: (Prism::Node) { () -> void } -> void
      def within(path, &block)
        name = Outline.written(path)
        return yield unless name

        outer = @nesting.first
        @nesting.unshift(name.start_with?("::") || outer.nil? ? name.delete_prefix("::") : "#{outer}::#{name}")
        begin
          yield
        ensure
          @nesting.shift
        end
      end
    end

    # A constant path as written, nil for anything but constants.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> String?
    def self.written(node)
      case node
      when Prism::ConstantReadNode then node.name.to_s
      when Prism::ConstantPathNode
        # Prism can recover an unfinished path with a missing name.
        name = node.name or return nil
        parent = node.parent
        return "::#{name}" if parent.nil?

        written(parent)&.then { "#{_1}::#{name}" }
      end
    end

    # A superclass written as a constant called with `[]` on one number,
    # such as `ActiveRecord::Migration[8.0]`, as `Path[number]`; nil for
    # anything else. Only the booted app can say which class the call
    # gives, so Reflect makes the call (Reflect#resolve); a number is all
    # it takes, since any other argument may run code of its own.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> String?
    def self.indexed(node)
      return nil unless node.is_a?(Prism::CallNode) && node.name == :[] && node.block.nil?

      arguments = node.arguments&.arguments || []
      number = arguments.first
      return nil unless arguments.size == 1 && (number.is_a?(Prism::FloatNode) || number.is_a?(Prism::IntegerNode))

      written(node.receiver)&.then { "#{_1}[#{number.slice}]" }
    end

    # "Struct" or "Data" as written when the node calls Struct.new or
    # Data.define, which makes a class whatever members it names; nil for
    # anything else.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> String?
    def self.record_maker(node)
      return nil unless node.is_a?(Prism::CallNode)

      written = written(node.receiver) or return nil
      kind = { ["Struct", :new] => "Struct", ["Data", :define] => "Data" }[[written.delete_prefix("::"), node.name]]
      kind && written
    end

    # The places of a text whose methods the text does not settle, each as
    # its line, the class or module it is written in (nil at the top), what
    # it is, and why the outline leaves it out: a define_method, a def in a
    # block that the outline does not read, a method_missing, which answers
    # names no def spells, and a Struct or Data class whose members are not
    # literal. A text that does not parse settles nothing, and says so once.
    # hooks and the blocks of Struct.new and Data.define are read as Outline.of
    # reads them.
    # @rbs text: String
    # @rbs hooks: Array[String]
    #: (String, ?hooks: Array[String]) -> Array[[Integer, String?, String, String]]
    def self.unsettled(text, hooks: [])
      result = Prism.parse(text)
      return [[1, nil, "file", "it does not parse, so sigfactory reads no class or module of it"]] unless result.success?

      found = [] #: Array[[Integer, String?, String, String]]
      # Each node with the class or module around it and how the outline
      # reads where it stands: :read, in a body it reads; :block, in a
      # block it does not read; :hook, in a hook's block, whose classes
      # and modules it reads and whose defs it does not.
      queue = [[result.value, nil, :read]] #: Array[[Prism::Node, String?, Symbol]]
      while (entry = queue.shift)
        node, owner, state = entry
        line = node.location.start_line
        case node
        when Prism::ClassNode, Prism::ModuleNode
          name = written(node.constant_path)
          owner = name && (name.start_with?("::") || owner.nil? ? name.delete_prefix("::") : "#{owner}::#{name}")
          state = :read if state == :hook
        when Prism::DefNode
          if node.name == :method_missing
            found << [line, owner, "method_missing", "it answers names that no def spells, so sigfactory declares none of them"]
          elsif state != :read
            found << [line, owner, "method #{node.name}", "it is defined in a block, which runs when the block does, so sigfactory leaves it out"]
          end
        when Prism::CallNode
          if %i[define_method define_singleton_method].include?(node.name) && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
            named = node.arguments&.arguments&.first
            label = named.is_a?(Prism::SymbolNode) ? " #{named.unescaped}" : ""
            found << [line, owner, "method#{label} (#{node.name})", "#{node.name} makes it when the code runs, so sigfactory leaves it out"]
          end
        when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode
          maker = record_maker(node.value)
          if maker && Reader.new(hooks).send(:record_of, node.value).nil?
            found << [line, owner, "#{maker.delete_prefix("::")} class #{node.name}", "its members are not written as literal symbols, so sigfactory writes the constant untyped"]
          end
        end
        node.compact_child_nodes.each do |child|
          inner = state
          if child.is_a?(Prism::BlockNode) && !record_maker(node)
            # A hook with no receiver at the top yields where it is written,
            # so the outline reads its block as the top, defs and all.
            inner = state == :read && hook?(node, hooks) ? (owner.nil? && node.is_a?(Prism::CallNode) && node.receiver.nil? ? :read : :hook) : :block
          end
          queue << [child, owner, inner]
        end
      end
      found.sort_by { [_1[0], _1[2]] }
    end

    # Whether the call is a hook the caller names, as "Receiver.method",
    # whose block the outline reads for its classes and modules.
    # @rbs node: Prism::Node
    # @rbs hooks: Array[String]
    #: (Prism::Node, Array[String]) -> bool
    def self.hook?(node, hooks)
      return false unless node.is_a?(Prism::CallNode)
      return node.block.is_a?(Prism::BlockNode) && hooks.include?(node.name.to_s) if node.receiver.nil?

      current = node #: Prism::CallNode
      chain = [] #: Array[String]
      loop do
        inner = current.receiver
        break unless inner.is_a?(Prism::CallNode) && inner.arguments.nil? && inner.block.nil?

        chain.unshift(inner.name.to_s)
        current = inner
      end
      root = written(current.receiver)&.delete_prefix("::") or return false
      hooks.include?([root, *chain, node.name.to_s].join("."))
    end

    # The classes and modules the text defines, by name. A text that does
    # not parse defines nothing here: what it would define is not settled.
    # hooks names the calls, as "Receiver.method", whose block the caller
    # knows runs: the classes, modules, and constants in such a block are
    # read as if written around it, because a block defines a constant
    # where it is written, whatever self it runs with.
    # Given the file's path, the example groups of an RSpec file are
    # classes too (Specs), each with the defs and the memoized helpers of
    # its block as its own methods.
    # @rbs text: String
    # @rbs hooks: Array[String]
    # @rbs path: String?
    # @rbs matchers: bool
    #: (String, ?hooks: Array[String], ?path: String?, ?matchers: bool) -> Array[Namespace]
    def self.of(text, hooks: [], path: nil, matchers: false)
      result = Prism.parse(text)
      return [] unless result.success?

      spaces = Reader.new(hooks, path).read(result.value, matchers: matchers)
      return spaces unless spaces.any? { |space| space.defined_methods.any?(&:attribute_writer) }

      # A define_method, or a def in a block the outline does not read, can
      # put another method in the writer's place when the code runs, and
      # only the booted app could say which one stands.
      unsure = unsettled(text, hooks: hooks).filter_map { |_, owner, what, _| owner if owner && what.start_with?("method") }
      spaces.map do |space|
        next space unless unsure.include?(space.name.delete_prefix("::"))

        space.with(defined_methods: space.defined_methods.map { _1.attribute_writer ? _1.with(attribute_writer: false) : _1 })
      end
    end

    # Writers have no Ruby assignment for the checker to report.
    # @rbs text: String
    # @rbs hooks: Array[String]
    #: (String, ?hooks: Array[String]) -> Array[[String, String]]
    def self.attribute_writers(text, hooks: [])
      return [] unless text.include?("attr_writer") || text.include?("attr_accessor")

      reader = Reader.new(hooks)
      reader.read(Prism.parse(text).value)
      reader.attribute_writers
    end

    # Ruby's own attribute readers of instances that a text leaves in
    # place: each owner, method, and the instance variable it returns. A
    # later def or alias of the name in the text takes the reader's place.
    # @rbs text: String
    # @rbs hooks: Array[String]
    #: (String, ?hooks: Array[String]) -> Array[[String, String, String]]
    def self.attribute_readers(text, hooks: [])
      return [] unless text.match?(/\battr(?:_reader|_accessor)?\b/)

      reader = Reader.new(hooks)
      reader.read(Prism.parse(text).value)
      reader.attribute_readers
    end

    # Each method an alias or alias_method makes of a def the text writes
    # in the same class or module, where the def still holds its name:
    # the owner, the alias, whether both are singleton methods, and the
    # name of the def it copies. An alias is the def as it was, so where
    # the name was written again after it, the alias is left out.
    # @rbs text: String
    # @rbs hooks: Array[String]
    #: (String, ?hooks: Array[String]) -> Array[[String, String, bool, String]]
    def self.aliases(text, hooks: [])
      return [] unless text.include?("alias")

      reader = Reader.new(hooks)
      reader.read(Prism.parse(text).value)
      reader.aliases
    end

    # The memoized helpers whose method returns what their block gives:
    # rspec-core's let, let!, subject, and subject! define a method that
    # stores what the block written with the call gives on its first call
    # and returns it. Each comes with the group's class, the method's name,
    # the line of the call, and why its block is not read as the method's
    # body, nil where it is. A block that leaves early (return, next,
    # break, redo, retry) gives another value, and one that calls super or
    # yields reaches what the text does not settle. Capybara's given is
    # left out: no contract says what it does.
    # @rbs text: String
    # @rbs path: String
    # @rbs hooks: Array[String]
    #: (String, path: String, ?hooks: Array[String]) -> Array[[String, String, Integer, String?]]
    def self.lets(text, path:, hooks: [])
      return [] unless text.include?("let") || text.include?("subject")

      result = Prism.parse(text)
      return [] unless result.success?

      reader = Reader.new(hooks, path)
      reader.read(result.value)
      opened = opened_groups(result.value, path)
      dynamic = dynamic_lets(result.value, reader.let_calls)
      reader.lets.map do |owner, name, node|
        [owner.start_with?("::") ? owner : "::#{owner}", name, node.location.start_line, dynamic || opened[owner] || let_refused(node)]
      end
    end

    # The calls that may add or change a method of a group, or of an
    # example, from anywhere in a file: a module mixed in, a shared group's
    # block run, a method made, copied, or removed by name, a block run on
    # a class or object, or a singleton class opened.
    DYNAMIC = %w[
      extend prepend include_context include_examples it_behaves_like it_should_behave_like
      define_method define_singleton_method alias_method remove_method undef_method
      instance_eval instance_exec class_eval class_exec module_eval module_exec singleton_class
    ].freeze #: Array[String]

    # Why no let of a file is read: the file holds something, anywhere,
    # that may add a let or change a method where the text does not settle
    # which group it reaches. A let is read only in a file whose every
    # memoized helper is a statement of a group's body (`read`), and that
    # holds none of the DYNAMIC calls, no `include` of a constant but as
    # a statement of a group's body (with no receiver, inside an example,
    # `include` is RSpec's matcher), no send whose name is not a literal
    # outside DYNAMIC and the memoized helpers, and no method_missing.
    # @rbs tree: Prism::Node
    # @rbs read: Array[Prism::CallNode]
    #: (Prism::Node, Array[Prism::CallNode]) -> String?
    def self.dynamic_lets(tree, read)
      parts = [tree] #: Array[Prism::Node]
      until parts.empty?
        part = parts.pop || raise
        at = part.location.start_line
        case part
        when Prism::DefNode
          return "the file defines #{part.name} at line #{at}" if %i[method_missing respond_to_missing?].include?(part.name)
        when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOperatorWriteNode,
             Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableTargetNode
          # rspec-core keeps the memoized values in its own variables.
          return "the file reads or writes #{part.name} at line #{at}, which may hold a memoized value" if part.name.start_with?("@__")
        when Prism::CallNode
          name = part.name.to_s
          found = if DYNAMIC.include?(name)
                    "`#{name}`"
                  elsif name == "include"
                    arguments = part.arguments&.arguments || []
                    "`include`" unless part.receiver.nil? && arguments.none? { _1.is_a?(Prism::ConstantReadNode) || _1.is_a?(Prism::ConstantPathNode) }
                  elsif %w[send public_send __send__ method public_method].include?(name)
                    first = part.arguments&.arguments&.first
                    sent = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
                    "`#{name}`" if sent.nil? || DYNAMIC.include?(sent) || Specs::LETS.include?(sent) || sent == "include"
                  # `subject` with no block and no argument reads the subject.
                  elsif Specs::LETS.include?(name) && (part.block || part.arguments) &&
                        (!part.receiver.nil? || read.none? { _1.equal?(part) })
                    "a `#{name}` that is not a statement of a group's body"
                  end
          return "the file calls #{found} at line #{at}, which may add a let or change a method of a group" if found
          # The memo a let reads, or the example itself handed to other
          # code (a partial double, a stub, a helper that changes it), may
          # answer the name with another value.
          return "the file calls `#{name}` at line #{at}, which reaches the memoized values" if Outline.reaches_memo?(part)
          if (part.arguments&.arguments || []).any? { Outline.holds_self?(_1) } || (part.receiver && name != "class" && Outline.holds_self?(part.receiver) && !part.receiver.is_a?(Prism::SelfNode))
            return "the file hands the example to `#{name}` at line #{at}, which may change what it answers"
          end
        end
        parts.concat(part.compact_child_nodes)
      end
      nil
    end

    # The calls that may give a group, or a group inside it, a method the
    # text does not settle: a shared group's block run in it, a module
    # mixed in, a method made, copied, or removed by name, a block run on
    # the class, or a name sent that may be any of these.
    OPENERS = %w[
      include_context include_examples it_behaves_like it_should_behave_like
      include extend prepend define_method define_singleton_method alias_method remove_method undef_method
      instance_eval instance_exec class_eval class_exec module_eval module_exec singleton_class
      send public_send __send__
    ].freeze #: Array[String]

    # Why the memoized helpers of each group (by its class's name) may not
    # be what their blocks give: the group, or a group inside it, holds
    # something that may define a name again where the text does not
    # settle it. A let's block calls the other methods of the example, and
    # in a group inside it those resolve through that group first, so what
    # opens a group opens every group around it too. The modules a group's
    # metadata mixes in answer behind the group's own lets, so they open
    # only the groups around it.
    # @rbs tree: Prism::Node
    # @rbs path: String
    #: (Prism::Node, String) -> Hash[String, String]
    def self.opened_groups(tree, path)
      opened = {} #: Hash[String, String]
      top = tree.is_a?(Prism::ProgramNode) ? tree.statements.body : [] #: Array[Prism::Node]
      queue = top.map { [_1, []] } #: Array[[Prism::Node, Array[String]]]
      until queue.empty?
        node, chain = queue.shift || raise
        line = Specs.opening(node)
        if line && node.is_a?(Prism::CallNode) && (block = node.block).is_a?(Prism::BlockNode)
          arguments = node.arguments&.arguments || []
          described = arguments.first
          plain = described.nil? || described.is_a?(Prism::StringNode) || described.is_a?(Prism::SymbolNode) ||
                  described.is_a?(Prism::ConstantReadNode) || described.is_a?(Prism::ConstantPathNode)
          unless chain.empty? || (plain && arguments.size <= 1)
            reason = "a group inside it takes metadata at line #{line}, which may mix modules into that group"
            chain.each { opened[_1] ||= reason }
          end
          inner = chain + [Specs.name(path, line)]
          body = block.body
          body.body.each { queue << [_1, inner] } if body.is_a?(Prism::StatementsNode)
        elsif !chain.empty?
          reach, at, what = opener(node)
          next unless reach

          reason = "#{what} at line #{at} may define a name of the example again"
          (reach == :around ? chain[0...-1] || [] : chain).each { opened[_1] ||= reason }
        end
      end
      opened
    end

    # The hooks of a group's class, which run their block on each example
    # with no argument or with `:each` or `:example`.
    GROUP_HOOKS = %w[before after around prepend_before append_before prepend_after append_after background].freeze #: Array[String]

    # The calls of a group's class that make an example of their block.
    EXAMPLE_CALLS = (Specs::INSTANCE_BLOCKS.keys - GROUP_HOOKS - Specs::LETS).freeze #: Array[String]

    # Whether a statement of a group's body is one whose effect on the
    # group's methods the text settles: a class, module, constant, or
    # local, a def, alias, or undef (which the outline reads), an example,
    # a hook that runs on each example, a memoized helper, or `each` over
    # examples alone. Any other statement, such as `include` or `extend`,
    # whose module's hook may call let, is not read.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.read_in_group?(node)
      case node
      when Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode, Prism::ConstantOrWriteNode,
           Prism::LocalVariableWriteNode, Prism::MultiWriteNode, Prism::DefNode, Prism::AliasMethodNode, Prism::UndefNode
        true
      when Prism::CallNode
        name = node.name.to_s
        if node.receiver.nil? && (Specs::INSTANCE_BLOCKS.key?(name) || GROUP_HOOKS.include?(name))
          return true unless GROUP_HOOKS.include?(name)

          arguments = node.arguments&.arguments || []
          first = arguments.first
          arguments.empty? || (arguments.one? && first.is_a?(Prism::SymbolNode) && %w[each example].include?(first.unescaped))
        elsif Specs::GROUPS.include?(name) && node.receiver.nil? && node.block.nil?
          # A group with no block is a pending one: RSpec makes no class.
          (node.arguments&.arguments || []).all? { _1.is_a?(Prism::StringNode) || _1.is_a?(Prism::SymbolNode) }
        elsif name == "each" && (block = node.block).is_a?(Prism::BlockNode)
          body = block.body
          body.is_a?(Prism::StatementsNode) &&
            body.body.all? { _1.is_a?(Prism::CallNode) && _1.receiver.nil? && EXAMPLE_CALLS.include?(_1.name.to_s) }
        else
          false
        end
      else
        false
      end
    end

    # What a statement of a group's body holds that may define a name the
    # text does not settle: whether it reaches the group itself or only
    # the groups around it, its line, and what it is. Only the statements
    # the text settles are read (read_in_group?), and then what their
    # blocks and bodies hold.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> [Symbol, Integer, String]?
    def self.opener(node)
      unless read_in_group?(node)
        what = node.is_a?(Prism::CallNode) ? "`#{node.name}`" : "a statement"
        return [:self, node.location.start_line, "#{what}, which sigfactory does not read in a group,"]
      end
      parts = case node
              when Prism::DefNode then node.body ? [node.body] : []
              when Prism::AliasMethodNode, Prism::UndefNode then []
              else [node]
              end #: Array[Prism::Node]
      until parts.empty?
        part = parts.pop || raise
        at = part.location.start_line
        case part
        when Prism::DefNode then return [:self, at, "a def inside a block or a def"]
        when Prism::AliasMethodNode, Prism::UndefNode, Prism::SingletonClassNode
          return [:self, at, "an alias, undef, or singleton class inside a block or a def"]
        when Prism::CallNode
          name = part.name.to_s
          return [:self, at, "a group the text does not read"] if Specs::GROUPS.include?(name) && Specs.group?(part)
          # In an example or a hook, `include` with no receiver is RSpec's
          # matcher, not Module#include.
          matcher = name == "include" && (part.receiver.nil? || part.receiver.is_a?(Prism::SelfNode))
          return [:self, at, "`#{name}`"] if OPENERS.include?(name) && on_self?(part.receiver) && !matcher && !sent_plainly?(part)
        end
        parts.concat(part.compact_child_nodes)
      end
      nil
    end

    # Whether a call's receiver is the example or its group: none, self,
    # or the class of self.
    # @rbs receiver: Prism::Node?
    #: (Prism::Node?) -> bool
    def self.on_self?(receiver)
      return true if receiver.nil? || receiver.is_a?(Prism::SelfNode)

      receiver.is_a?(Prism::CallNode) && %i[class singleton_class].include?(receiver.name) &&
        (receiver.receiver.nil? || receiver.receiver.is_a?(Prism::SelfNode))
    end

    # Whether a send names, as a literal, a method that is no opener.
    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def self.sent_plainly?(call)
      return false unless %w[send public_send __send__].include?(call.name.to_s)

      first = call.arguments&.arguments&.first
      name = case first
             when Prism::SymbolNode then first.unescaped
             when Prism::StringNode then first.unescaped
             end
      !name.nil? && !OPENERS.include?(name)
    end

    # Whether a call may reach the memo of an example: rspec-core's own
    # readers of it, or an instance variable read or written by a name
    # that is not a literal, on self, or starting with `@__`, where
    # rspec-core keeps its own.
    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def self.reaches_memo?(call)
      name = call.name.to_s
      return true if name.start_with?("__memoized")
      return false unless name.start_with?("instance_variable")

      first = call.arguments&.arguments&.first
      named = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
      receiver = call.receiver
      named.nil? || named.start_with?("@__") || receiver.nil? || holds_self?(receiver)
    end

    # Calls that give their receiver back, or hand it to a block, or a
    # value that answers it (Method#receiver, Binding#receiver).
    SELF_GIVERS = %i[itself then yield_self tap method public_method singleton_method public_send send __send__ binding instance_eval instance_exec].freeze #: Array[Symbol]

    # The first line where a text takes self as a value: self anywhere
    # but as the receiver of a call written on it, or a call on self of
    # SELF_GIVERS, whose result or block parameter is self. Nil where it
    # holds none. ObjectSpace reaches any object, the example among them.
    # @rbs tree: Prism::Node
    #: (Prism::Node) -> Integer?
    def self.example_escapes(tree)
      pending = [[tree, nil]] #: Array[[Prism::Node, Prism::Node?]]
      until pending.empty?
        node, parent = pending.pop || raise
        line = node.location.start_line
        case node
        when Prism::SelfNode
          return line unless parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node) && !SELF_GIVERS.include?(parent.name)
        when Prism::CallNode
          if node.receiver.nil? && SELF_GIVERS.include?(node.name)
            sends = %i[send public_send __send__].include?(node.name)
            first = node.arguments&.arguments&.first
            sent = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
            # A send of a literal name gives what that method gives.
            return line unless sends && sent && !SELF_GIVERS.map(&:to_s).include?(sent)
          end
        when Prism::ConstantReadNode
          return line if node.name == :ObjectSpace
        end
        node.compact_child_nodes.each { pending << [_1, node] }
      end
      nil
    end

    # Whether an expression holds self, other than as the receiver of a
    # call written on it (`self.x`), which reads the example and hands it
    # nowhere.
    # @rbs node: Prism::Node
    #: (Prism::Node) -> bool
    def self.holds_self?(node)
      return true if node.is_a?(Prism::SelfNode)

      parts = node.compact_child_nodes
      parts = parts.reject { _1.equal?(node.receiver) && _1.is_a?(Prism::SelfNode) } if node.is_a?(Prism::CallNode)
      parts.any? { holds_self?(_1) }
    end

    # Where a file of the tests may add a let to groups of other files: a
    # memoized helper that is not a statement of a group's body (in a
    # module's included block, a method, or a loop), one called on a
    # receiver, or a send whose name is not a literal or is a memoized
    # helper's. Nil where it holds none.
    # @rbs text: String
    # @rbs path: String
    #: (String, path: String) -> String?
    def self.adds_lets(text, path:)

      result = Prism.parse(text)
      return nil unless result.success?

      # Once the example is held in a value, any code may stub it or
      # change its memo through that value, as `me = self; allow(me)` and
      # `allow(itself)` do, so the place is not one the checks below see.
      if (line = Outline.example_escapes(result.value))
        return "#{path} holds the example as a value at line #{line}, which any code may then change"
      end
      reader = Reader.new([], path)
      reader.read(result.value)
      read = reader.let_calls
      parts = [result.value] #: Array[Prism::Node]
      until parts.empty?
        part = parts.pop || raise
        if part.is_a?(Prism::CallNode)
          name = part.name.to_s
          if Specs::LETS.include?(name) && (part.block || part.arguments) && (!part.receiver.nil? || read.none? { _1.equal?(part) })
            return "#{path} calls #{name} at line #{part.location.start_line} outside a group's body"
          end
          if %w[send public_send __send__ method public_method].include?(name)
            first = part.arguments&.arguments&.first
            sent = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? first.unescaped : nil
            return "#{path} sends a name that may be let at line #{part.location.start_line}" if sent.nil? || Specs::LETS.include?(sent)
          end
          # A hook of the configuration runs in every example, so what
          # reaches the memo or hands out the example there reaches every
          # let.
          if Outline.reaches_memo?(part)
            return "#{path} calls #{name} at line #{part.location.start_line}, which reaches the memoized values"
          end
          if (part.arguments&.arguments || []).any? { Outline.holds_self?(_1) }
            return "#{path} hands self to #{name} at line #{part.location.start_line}, which may change what an example answers"
          end
        end
        if (part.is_a?(Prism::InstanceVariableReadNode) || part.is_a?(Prism::InstanceVariableWriteNode) ||
            part.is_a?(Prism::InstanceVariableOperatorWriteNode) || part.is_a?(Prism::InstanceVariableOrWriteNode) ||
            part.is_a?(Prism::InstanceVariableAndWriteNode) || part.is_a?(Prism::InstanceVariableTargetNode)) && part.name.start_with?("@__")
          return "#{path} reads or writes #{part.name} at line #{part.location.start_line}, which may hold a memoized value"
        end
        parts.concat(part.compact_child_nodes)
      end
      nil
    end

    # Whether a text may prepend a module to every group, as
    # `config.prepend` in `RSpec.configure` does, ahead of each group's
    # own lets.
    # @rbs text: String
    #: (String) -> bool
    def self.prepends_to_groups?(text)
      return false unless text.include?("prepend")

      result = Prism.parse(text)
      parts = [result.value] #: Array[Prism::Node]
      until parts.empty?
        part = parts.pop || raise
        if part.is_a?(Prism::CallNode) && part.name == :prepend
          receiver = part.receiver
          return true if receiver.is_a?(Prism::LocalVariableReadNode) || (receiver.is_a?(Prism::CallNode) && receiver.name == :configuration)
        end
        parts.concat(part.compact_child_nodes)
      end
      false
    end

    # The memoized helpers of rspec-core whose block becomes the method.
    MEMOIZED = %w[let let! subject subject!].freeze #: Array[String]

    # Why a memoized helper's block is not read as its method's body.
    # @rbs node: Prism::CallNode
    #: (Prism::CallNode) -> String?
    def self.let_refused(node)
      return "#{node.name} is no memoized helper of rspec-core" unless MEMOIZED.include?(node.name.to_s)

      block = node.block
      return "the block is passed, not written with the call" unless block.is_a?(Prism::BlockNode)

      body = block.body or return nil
      # Each part with how many blocks inside the let's block it is: a
      # local deeper than that is the group body's, which the block reads
      # when an example runs, after the body may have written it again,
      # while the checker gives it the type it has where the block is
      # written.
      stack = [[body, 0]] #: Array[[Prism::Node, Integer]]
      while (pair = stack.pop)
        part, depth = pair
        at = part.location.start_line
        case part
        when Prism::ReturnNode, Prism::NextNode, Prism::BreakNode, Prism::RedoNode, Prism::RetryNode
          return "the block leaves early at line #{at}"
        when Prism::SuperNode, Prism::ForwardingSuperNode, Prism::YieldNode
          return "the block calls super or yields at line #{at}"
        when Prism::LocalVariableReadNode, Prism::LocalVariableWriteNode, Prism::LocalVariableOperatorWriteNode,
             Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode, Prism::LocalVariableTargetNode
          return "the block reads or writes `#{part.name}` of the group's body at line #{at}" if part.depth > depth
        end
        inner = part.is_a?(Prism::BlockNode) || part.is_a?(Prism::LambdaNode) ? depth + 1 : depth
        part.compact_child_nodes.each { stack << [_1, inner] }
      end
      names = Reassigned.unfollowed_in(body)
      "the block writes #{names.map { "`#{_1}`" }.join(", ")} again where the checker does not follow" unless names.empty?
    end

    # Each instance method that Active Support's delegate makes and no
    # later def replaces: the owner, the method, the name it calls, the
    # target as written (`to:`), and whether it returns nil for a nil
    # target (`allow_nil: true`), nil where the text does not settle that.
    # @rbs text: String
    # @rbs hooks: Array[String]
    #: (String, ?hooks: Array[String]) -> Array[[String, String, String, String, bool?]]
    def self.delegations(text, hooks: [])
      return [] unless text.include?("delegate")

      reader = Reader.new(hooks)
      reader.read(Prism.parse(text).value)
      reader.delegations
    end

    # What one class or module has gathered so far. Methods are keyed by
    # whether they are singleton and by name, so a later definition
    # replaces an earlier one, as it does when Ruby loads the text.
    class Builder
      attr_reader :name #: String
      attr_reader :kind #: String
      attr_accessor :superclass #: Reference?
      attr_accessor :record #: Facts::Record?
      # Whether the class is one RSpec makes for an example group.
      attr_accessor :spec #: bool
      attr_reader :includes #: Array[Reference]
      attr_reader :extends #: Array[Reference]
      attr_reader :constants #: Array[String]
      attr_reader :private_constants #: Array[String]
      attr_reader :defined #: Hash[[bool, String], Facts::Method]
      # What each method's definition is, as Ruby compares two: each def
      # its own, an attribute by its kind and name, and an alias or a
      # module function's copy the one it copies.
      attr_reader :origins #: Hash[[bool, String], Object]
      attr_reader :ran #: Array[String]
      attr_accessor :tests #: (Reference | false)?

      # @rbs name: String
      # @rbs kind: String
      def initialize(name, kind) #: void
        @name = name
        @kind = kind
        @superclass = nil
        @record = nil
        @spec = false
        @includes = []
        @extends = []
        @constants = []
        @private_constants = []
        @defined = {}
        @origins = {}
        @ran = []
        @tests = nil
      end

      #: () -> Namespace
      def to_namespace
        Namespace.new(
          name: name, kind: kind, superclass: superclass, includes: includes, extends: extends,
          constants: (constants - private_constants).uniq.sort,
          private_constants: (constants & private_constants).uniq.sort,
          defined_methods: defined.values.sort_by { [_1.singleton ? 1 : 0, _1.name] },
          record: record, ran: ran.uniq, tests: tests
        )
      end
    end

    # The body being read: the class or module it defines into, whether it
    # is the body of `class << self`, the names around it, and the
    # visibility and module_function mode a bare def there takes.
    class Frame
      attr_reader :builder #: Builder
      attr_reader :singleton #: bool
      attr_reader :nesting #: Array[String]
      attr_accessor :visibility #: String
      attr_accessor :module_function #: bool

      # @rbs builder: Builder
      # @rbs singleton: bool
      # @rbs nesting: Array[String]
      def initialize(builder, singleton, nesting) #: void
        @builder = builder
        @singleton = singleton
        @nesting = nesting
        @visibility = "public"
        @module_function = false
      end
    end

    # Reads one parsed text, statement by statement in the order Ruby runs
    # them, because a later statement can change what an earlier one
    # defined: a visibility call, an alias, a second def.
    class Reader
      # A call of the writer can store a value the assignments in the file never show.
      attr_reader :attribute_writers #: Array[[String, String]]

      # @rbs @found: Hash[String, Builder]
      # @rbs @hooks: Array[String]
      # @rbs @path: String?
      # @rbs @lets: Array[[Builder, String, Prism::CallNode, Object]]

      # @rbs hooks: Array[String]
      # @rbs path: String?
      def initialize(hooks, path = nil) #: void
        @attribute_writers = []
        @lets = []
        @found = {} #: Hash[String, Builder]
        @hooks = hooks
        @path = path
      end

      # @rbs program: Prism::ProgramNode
      # @rbs matchers: bool
      #: (Prism::ProgramNode, ?matchers: bool) -> Array[Namespace]
      def read(program, matchers: false)
        if matchers && (path = @path)
          program.statements.body.each do |node|
            matcher = Specs.matcher(node, path) or next
            name, _, body = matcher
            @found["Sigfactory"] ||= Builder.new("Sigfactory", "module")
            builder = @found[name] = Builder.new(name, "class")
            statements(body, Frame.new(builder, false, []))
          end
        end
        statements(program.statements, nil)
        required = program.statements.body.filter_map { Outline.ran(_1) if _1.is_a?(Prism::CallNode) }.select { _1.start_with?("require ") }
        @found.each_value { _1.ran.concat(required) }
        @found.values.map(&:to_namespace)
      end

      # After read: the instance methods whose definition is still an
      # attribute's reader.
      #: () -> Array[[String, String, String]]
      def attribute_readers
        @found.values.flat_map do |builder|
          builder.origins.filter_map do |key, origin|
            singleton, name = key
            next if singleton || !origin.is_a?(Array) || origin[0] != :reader

            found = ["::#{builder.name}", name, "@#{origin[1]}"] #: [String, String, String]
            found
          end
        end.sort_by { _1.join(" ") }
      end

      # Every memoized helper read as a statement of a group's body, also
      # one a later statement replaces (Outline.dynamic_lets).
      #: () -> Array[Prism::CallNode]
      def let_calls
        @lets.map { _1[2] }
      end

      # Each method a memoized helper defines that no later statement of
      # its group replaces: the group's class, the name, and the call
      # (Outline.lets).
      #: () -> Array[[String, String, Prism::CallNode]]
      def lets
        @lets.filter_map do |builder, name, node, origin|
          [builder.name, name, node] if builder.origins[[false, name]].equal?(origin)
        end
      end

      # After read: the methods whose definition is a def written under
      # another name that still holds it.
      #: () -> Array[[String, String, bool, String]]
      def aliases
        @found.values.flat_map do |builder|
          builder.origins.filter_map do |key, origin|
            singleton, name = key
            next unless origin.is_a?(Array) && origin[0] == :def && origin[1] == singleton && origin[2] != name
            next unless builder.origins[[singleton, origin[2]]].equal?(origin)

            found = ["::#{builder.name}", name, singleton, origin[2].to_s] #: [String, String, bool, String]
            found
          end
        end.sort_by { [_1[0], _1[1], _1[2] ? 1 : 0] }
      end

      # After read: the instance methods whose definition is still a
      # delegate's.
      #: () -> Array[[String, String, String, String, bool?]]
      def delegations
        @found.values.flat_map do |builder|
          builder.origins.filter_map do |key, origin|
            singleton, name = key
            next if singleton || !origin.is_a?(Array) || origin[0] != :delegate

            found = ["::#{builder.name}", name, origin[2], origin[3], origin[4]] #: [String, String, String, String, bool?]
            found
          end
        end.sort_by { _1.take(4).join(" ") }
      end

      private

      # @rbs node: Prism::Node?
      # @rbs frame: Frame?
      #: (Prism::Node?, Frame?) -> void
      def statements(node, frame)
        return unless node.is_a?(Prism::StatementsNode)

        node.body.each { statement(_1, frame) }
      end

      # A statement at the top of the text or of a class body. Anything
      # that runs only on a condition, or in a block, does not settle what
      # is defined, so it is passed over, but for the block of a hook the
      # caller names.
      # @rbs node: Prism::Node
      # @rbs frame: Frame?
      #: (Prism::Node, Frame?) -> void
      def statement(node, frame)
        return group(node, frame) if spec?(node, frame)
        # Ruby defines a class, a module, or a constant written in a
        # group's block where the block is written, not on the group.
        return if frame&.builder&.spec && (node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode) ||
                                            node.is_a?(Prism::ConstantWriteNode) || node.is_a?(Prism::ConstantOrWriteNode))
        return let(node, frame) if frame&.builder&.spec && node.is_a?(Prism::CallNode) && node.receiver.nil? && Specs::LETS.include?(node.name.to_s)

        case node
        when Prism::ClassNode, Prism::ModuleNode then namespace(node, frame)
        when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode then constant(node, frame)
        when Prism::CallNode then return hooked(node, frame) if hook?(node)
        end
        return top_level(node) if frame.nil? && node.is_a?(Prism::DefNode)
        return unless frame

        case node
        when Prism::SingletonClassNode then singleton_class(node, frame)
        when Prism::DefNode then define(node, frame)
        when Prism::CallNode
          if node.receiver.nil?
            macro(node, frame)
            (said = Outline.ran(node)) && !frame.singleton && frame.builder.ran << said
          end
        when Prism::AliasMethodNode then alias_of(node.new_name, node.old_name, frame)
        when Prism::UndefNode then node.names.each { remove(literal(_1), frame) }
        end
      end

      # Whether the call opens an example group that gets a class: the
      # file's path is known, and the call is at the top of the file or in
      # the block of a group that has one.
      # @rbs node: Prism::Node
      # @rbs frame: Frame?
      #: (Prism::Node, Frame?) -> bool
      def spec?(node, frame)
        !@path.nil? && (frame.nil? || frame.builder.spec) && !Specs.opening(node).nil?
      end

      # The class of an example group, a subclass of the group around it or
      # of RSpec's, and its block read as the class's body, with the
      # nesting of the place the block is written.
      # @rbs node: Prism::Node
      # @rbs frame: Frame?
      #: (Prism::Node, Frame?) -> void
      def group(node, frame)
        path = @path or return
        line = Specs.opening(node) or return
        return unless node.is_a?(Prism::CallNode) && (block = node.block).is_a?(Prism::BlockNode)

        names = Specs::NAMESPACE.split("::")
        names.each_index do |at|
          module_name = names.take(at + 1).join("::")
          @found[module_name] ||= Builder.new(module_name, "module")
        end
        name = Specs.name(path, line)
        builder = (@found[name] ||= Builder.new(name, "class"))
        builder.spec = true
        # Only an outer description can name the module without looking
        # through a parent group's metadata.
        if !frame && (first = node.arguments&.arguments&.first) && (described = constant_path(first))
          builder.tests = Reference.new(path: described, nesting: [])
        end
        outer = frame&.nesting || []
        parent = frame ? "::#{frame.builder.name}" : "::#{Specs::EXAMPLE_GROUP}"
        builder.superclass = Reference.new(path: parent, nesting: [])
        statements(block.body, Frame.new(builder, false, outer))
      end

      # The methods a memoized helper defines on its group: the name its
      # first argument gives as a literal, and `subject` for `subject`.
      # @rbs node: Prism::CallNode
      # @rbs frame: Frame
      #: (Prism::CallNode, Frame) -> void
      def let(node, frame)
        named = literal(node.arguments&.arguments&.first)
        names = node.name.to_s.start_with?("subject") ? ["subject", named] : [named]
        names.compact.uniq.each do |name|
          origin = Object.new
          put(frame.builder, false, name, "public", [], origin)
          @lets << [frame.builder, name, node, origin]
        end
      end

      # A call the caller says runs its block, such as a load hook. A
      # name with no receiver, such as Rake's `namespace`, is a call on
      # self whose block runs where it is written.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> bool
      def hook?(node)
        return false unless node.block.is_a?(Prism::BlockNode)
        return @hooks.include?(node.name.to_s) if node.receiver.nil?

        receiver = chain(node.receiver)
        !receiver.nil? && @hooks.include?("#{receiver}.#{node.name}")
      end

      # A receiver as written: a constant, or calls without arguments on
      # one, such as Rails.application.config. nil for anything else.
      # @rbs node: Prism::Node?
      #: (Prism::Node?) -> String?
      def chain(node)
        return constant_path(node)&.delete_prefix("::") unless node.is_a?(Prism::CallNode)
        return nil unless node.arguments.nil? && node.block.nil?

        (receiver = chain(node.receiver)) && "#{receiver}.#{node.name}"
      end

      # The classes, modules, and constants of a hook's block. Its methods
      # and macros run on whatever self the hook gives, which the text does
      # not settle, so they are passed over: a load hook runs its block
      # with instance_eval, which makes a def there the base's own. A hook
      # with no receiver yields to its block where it is written, so a def
      # in it at the top of the text is the top level's, a private method
      # of Object, as Ruby makes a def in a block it does not evaluate on
      # another object.
      # @rbs node: Prism::CallNode
      # @rbs frame: Frame?
      #: (Prism::CallNode, Frame?) -> void
      def hooked(node, frame)
        body = node.block&.then { _1.is_a?(Prism::BlockNode) ? _1.body : nil }
        return unless body.is_a?(Prism::StatementsNode)

        body.body.each do |inner|
          case inner
          when Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode, Prism::ConstantOrWriteNode then statement(inner, frame)
          when Prism::DefNode then top_level(inner) if frame.nil? && node.receiver.nil?
          when Prism::CallNode then hooked(inner, frame) if hook?(inner)
          end
        end
      end

      # Ruby makes a def at the top of a file a private method of Object,
      # so every object answers it with self as the receiver, such as a
      # test that calls a helper its test helper file defines. `def
      # self.x` there is a method of the main object alone, which no other
      # code reaches by self, so it is passed over.
      # @rbs node: Prism::DefNode
      #: (Prism::DefNode) -> void
      def top_level(node)
        return if node.receiver

        frame = Frame.new((@found["Object"] ||= Builder.new("Object", "class")), false, [])
        frame.visibility = "private"
        define(node, frame)
      end

      # @rbs node: Prism::ClassNode | Prism::ModuleNode
      # @rbs frame: Frame?
      #: (Prism::ClassNode | Prism::ModuleNode, Frame?) -> void
      def namespace(node, frame)
        return if frame&.singleton

        name = defined_name(node.constant_path, frame) or return
        kind = node.is_a?(Prism::ClassNode) ? "class" : "module"
        builder = (@found[name] ||= Builder.new(name, kind))
        outer = frame&.nesting || []
        superclass = node.superclass if node.is_a?(Prism::ClassNode)
        if superclass && !record(superclass, builder, outer)
          builder.superclass ||= Reference.new(path: constant_path(superclass) || Outline.indexed(superclass) || superclass.slice, nesting: outer)
        end
        statements(node.body, Frame.new(builder, false, [name, *outer]))
      end

      # The name a class or module statement defines. A bare name defines
      # it in the class or module around it. A scoped name, such as
      # Admin::OrderTest, looks its scope up through constants the text
      # may not show, so one inside another namespace is passed over.
      # @rbs path: Prism::Node
      # @rbs frame: Frame?
      #: (Prism::Node, Frame?) -> String?
      def defined_name(path, frame)
        case path
        when Prism::ConstantReadNode then frame ? "#{frame.builder.name}::#{path.name}" : path.name.to_s
        when Prism::ConstantPathNode
          written = constant_path(path) or return nil
          return written.delete_prefix("::") if written.start_with?("::")

          frame ? nil : written
        end
      end

      # A constant path as written, nil for anything but constants.
      # @rbs node: Prism::Node?
      #: (Prism::Node?) -> String?
      def constant_path(node) = Outline.written(node)

      # @rbs node: Prism::SingletonClassNode
      # @rbs frame: Frame
      #: (Prism::SingletonClassNode, Frame) -> void
      def singleton_class(node, frame)
        return unless node.expression.is_a?(Prism::SelfNode) && !frame.singleton

        statements(node.body, Frame.new(frame.builder, true, frame.nesting))
      end

      # `X = Struct.new(:a)` and `X = Data.define(:a)` make a class named
      # X; any other value is a constant.
      # @rbs node: Prism::ConstantWriteNode | Prism::ConstantOrWriteNode
      # @rbs frame: Frame?
      #: (Prism::ConstantWriteNode | Prism::ConstantOrWriteNode, Frame?) -> void
      def constant(node, frame)
        return if frame&.singleton

        # Struct.new or Data.define with members the text does not spell
        # makes a class whose readers and new no outline can name: a class
        # with none of them would refuse every call of one, so it stays a
        # constant, which the skeleton writes untyped.
        unless record_of(node.value)
          frame&.builder&.constants&.push(node.name.to_s)
          return
        end

        name = frame ? "#{frame.builder.name}::#{node.name}" : node.name.to_s
        record(node.value, (@found[name] ||= Builder.new(name, "class")), frame&.nesting || [])
      end

      # Makes the class a Struct or Data class when the value makes one,
      # and says whether it did. The superclass is Struct or Data as
      # written, which the caller resolves like any other name.
      # @rbs node: Prism::Node
      # @rbs builder: Builder
      # @rbs outer: Array[String]
      #: (Prism::Node, Builder, Array[String]) -> bool
      def record(node, builder, outer)
        record = record_of(node) or return false
        return false unless node.is_a?(Prism::CallNode)

        builder.record ||= record
        builder.superclass ||= Reference.new(path: constant_path(node.receiver).to_s, nesting: outer)
        # Struct.new and Data.define run their block on the class they
        # make, with the constants of the place they are called from.
        block = node.block
        statements(block.body, Frame.new(builder, false, outer)) if block.is_a?(Prism::BlockNode)
        true
      end

      # The members of Struct.new or Data.define when the call names them
      # all as literal symbols, with Struct's keyword_init when it is a
      # literal. A splat, a name for the Struct class, or any other option
      # leaves the class unsettled.
      # @rbs node: Prism::Node
      #: (Prism::Node) -> Facts::Record?
      def record_of(node)
        return nil unless node.is_a?(Prism::CallNode)

        kind = { ["Struct", :new] => "struct", ["Data", :define] => "data" }.fetch([constant_path(node.receiver)&.delete_prefix("::"), node.name], nil)
        return nil unless kind

        arguments = node.arguments&.arguments || []
        last = arguments.last
        options = last if last.is_a?(Prism::KeywordHashNode)
        members = options ? arguments[0...-1].to_a : arguments
        return nil unless members.all?(Prism::SymbolNode)

        keyword_init = nil #: bool?
        if options
          return nil unless kind == "struct" && options.elements.size == 1

          pair = options.elements.first
          return nil unless pair.is_a?(Prism::AssocNode) && literal(pair.key) == "keyword_init"

          case pair.value
          when Prism::TrueNode then keyword_init = true
          when Prism::FalseNode then keyword_init = false
          when Prism::NilNode then keyword_init = nil
          else return nil
          end
        end
        fields = members.map { literal(_1).to_s }
        Facts::Record.new(kind: kind, fields: fields, keyword_init: keyword_init)
      end

      # Defines the method and says which it is, nil when the def is not
      # one on this class or module or its singleton.
      # @rbs node: Prism::DefNode
      # @rbs frame: Frame
      #: (Prism::DefNode, Frame) -> [bool, String]?
      def define(node, frame)
        receiver = node.receiver
        return nil if receiver && (!receiver.is_a?(Prism::SelfNode) || frame.singleton)

        singleton = frame.singleton || !receiver.nil?
        name = node.name.to_s
        parameters = parameters(node.parameters)
        visibility =
          if receiver then "public"
          elsif !singleton && ALWAYS_PRIVATE.include?(name) then "private"
          else frame.visibility
          end
        # Each def is its own, and keeps the name it was written with, so an
        # alias of it can say which def it copies (Outline.aliases).
        origin = [:def, singleton, name, Object.new]
        put(frame.builder, singleton, name, visibility, parameters, origin)
        # A module function is also a public method of the module itself.
        put(frame.builder, true, name, "public", parameters, origin) if frame.module_function && !singleton
        [singleton, name]
      end

      # @rbs builder: Builder
      # @rbs singleton: bool
      # @rbs name: String
      # @rbs visibility: String
      # @rbs parameters: Array[Facts::Parameter]
      # @rbs origin: Object
      #: (Builder, bool, String, String, Array[Facts::Parameter], Object) -> void
      def put(builder, singleton, name, visibility, parameters, origin)
        # A name of bytes that are not valid in its encoding, as a define_method
        # of an image's magic number gives, has no form RBS can write, and only
        # a send by that literal reaches it, which the checker leaves untyped.
        return unless name.valid_encoding?

        # attr_writer and attr_accessor make Ruby's own writer, and an alias
        # copies it; a def of the name takes its place, with another origin.
        writer = origin.is_a?(Array) && origin[0] == :writer && !singleton
        builder.defined[[singleton, name]] = Facts::Method.new(name: name, singleton: singleton, visibility: visibility, attribute_writer: writer, parameters: parameters)
        builder.origins[[singleton, name]] = origin
      end

      # The parameters as Method#parameters gives them, which names an
      # anonymous rest, keyword rest, or block by its sigil.
      # @rbs node: Prism::ParametersNode?
      #: (Prism::ParametersNode?) -> Array[Facts::Parameter]
      def parameters(node)
        return [] unless node

        list = [] #: Array[Facts::Parameter]
        node.requireds.each { list << required(_1) }
        node.optionals.each { list << Facts::Parameter.new(kind: "opt", name: _1.name.to_s) }
        rest = node.rest
        list << Facts::Parameter.new(kind: "rest", name: rest.name&.to_s || "*") if rest.is_a?(Prism::RestParameterNode)
        node.posts.each { list << required(_1) }
        # Ruby lists the required keywords before the optional ones, in
        # whatever order they are written.
        required, optional = node.keywords.partition { _1.is_a?(Prism::RequiredKeywordParameterNode) }
        required.each { list << Facts::Parameter.new(kind: "keyreq", name: _1.name.to_s) }
        optional.each { list << Facts::Parameter.new(kind: "key", name: _1.name.to_s) }
        case (keyword_rest = node.keyword_rest)
        when Prism::KeywordRestParameterNode then list << Facts::Parameter.new(kind: "keyrest", name: keyword_rest.name&.to_s || "**")
        when Prism::NoKeywordsParameterNode then list << Facts::Parameter.new(kind: "nokey", name: nil)
        when Prism::ForwardingParameterNode then return list + FORWARDING
        end
        block = node.block
        list << Facts::Parameter.new(kind: "block", name: block.name&.to_s || "&") if block
        list
      end

      # A destructured parameter, such as (a, b), has no name of its own.
      # @rbs node: Prism::Node
      #: (Prism::Node) -> Facts::Parameter
      def required(node)
        Facts::Parameter.new(kind: "req", name: node.is_a?(Prism::RequiredParameterNode) ? node.name.to_s : nil)
      end

      # A call with no receiver in a class body that changes what the class
      # defines. It returns the methods it defined, so that a visibility
      # call around it, such as `private attr_reader :x`, can reach them.
      # @rbs node: Prism::CallNode
      # @rbs frame: Frame
      #: (Prism::CallNode, Frame) -> Array[[bool, String]]
      def macro(node, frame)
        arguments = node.arguments&.arguments || []
        case node.name
        when :include, :extend then mix(node.name, arguments, frame)
        when :public, :private, :protected then visibility(node.name.to_s, arguments, frame)
        when :public_class_method, :private_class_method then class_visibility(node.name, arguments, frame)
        when :module_function then module_function(arguments, frame)
        when :attr_reader, :attr_writer, :attr_accessor, :attr then return attributes(node.name, arguments, frame)
        when :delegate then return delegated(arguments, frame)
        when :tests then frame.builder.tests = tested(arguments, frame) unless frame.singleton
        when :alias_method
          return [] unless arguments.size == 2

          key = alias_of(arguments[0], arguments[1], frame)
          return key ? [key] : []
        when :private_constant
          frame.builder.private_constants.concat(arguments.filter_map { literal(_1) }) unless frame.singleton
        when :remove_method, :undef_method then arguments.each { remove(literal(_1), frame) }
        end
        []
      end

      # The helper Action View's `tests` names: one constant as written.
      # A symbol or a string goes through the app's inflections to a name,
      # which the text does not settle, so it is false, as anything else.
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (Array[Prism::Node], Frame) -> (Reference | false)
      def tested(arguments, frame)
        path = arguments.size == 1 ? constant_path(arguments.first) : nil
        path ? Reference.new(path: path, nesting: frame.nesting) : false
      end

      # include and extend, each mixing its arguments in from the last, so
      # that `include A, B` puts A before B among the ancestors. A module
      # already mixed in stays where it was.
      # @rbs name: Symbol
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (Symbol, Array[Prism::Node], Frame) -> void
      def mix(name, arguments, frame)
        return if frame.singleton && name == :extend

        list = name == :include && !frame.singleton ? frame.builder.includes : frame.builder.extends
        arguments.reverse_each do |argument|
          reference =
            if argument.is_a?(Prism::SelfNode) then Reference.new(path: "::#{frame.builder.name}", nesting: [])
            elsif argument.is_a?(Prism::CallNode) && argument.slice == ROUTES
              Reference.new(path: ROUTES, nesting: [])
            elsif (path = constant_path(argument)) then Reference.new(path: path, nesting: frame.nesting)
            end
          list << reference if reference && !list.include?(reference)
        end
      end

      # A bare visibility call sets the visibility of the defs after it,
      # and ends module_function's; with arguments it sets theirs.
      # @rbs visibility: String
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (String, Array[Prism::Node], Frame) -> void
      def visibility(visibility, arguments, frame)
        if arguments.empty?
          frame.visibility = visibility
          frame.module_function = false
          return
        end
        arguments.flat_map { named(_1, frame, frame.singleton) }.each { set_visibility(frame.builder, _1, visibility) }
      end

      # @rbs name: Symbol
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (Symbol, Array[Prism::Node], Frame) -> void
      def class_visibility(name, arguments, frame)
        return if frame.singleton

        visibility = name == :private_class_method ? "private" : "public"
        arguments.flat_map { named(_1, frame, true) }.each { set_visibility(frame.builder, _1, visibility) }
      end

      # module_function makes each method a private instance method and a
      # public method of the module, which keeps the parameters the method
      # had then. Bare, it does so for the defs after it.
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (Array[Prism::Node], Frame) -> void
      def module_function(arguments, frame)
        return unless frame.builder.kind == "module" && !frame.singleton

        if arguments.empty?
          frame.visibility = "private"
          frame.module_function = true
          return
        end
        arguments.flat_map { named(_1, frame, false) }.each do |key|
          method = frame.builder.defined[key] or next
          frame.builder.defined[key] = method.with(visibility: "private")
          origin = frame.builder.origins.fetch(key)
          # A class leaves a method as it is when the same definition is set
          # on it again, and the module's singleton class is a class.
          next if frame.builder.origins[[true, method.name]] == origin

          put(frame.builder, true, method.name, "public", method.parameters, origin)
        end
      end

      # The methods an argument of a visibility call names, on the side
      # the call looks them up on: a literal name, an array of them, or the
      # names a def or a macro there returns. A def or a macro is run
      # first, and returns only names, so `private def self.x` looks up an
      # instance method x, as Ruby does.
      # @rbs node: Prism::Node
      # @rbs frame: Frame
      # @rbs singleton: bool
      #: (Prism::Node, Frame, bool) -> Array[[bool, String]]
      def named(node, frame, singleton)
        return node.elements.flat_map { named(_1, frame, singleton) } if node.is_a?(Prism::ArrayNode)

        names = [] #: Array[String]
        case node
        when Prism::SymbolNode, Prism::StringNode then names << literal(node).to_s
        when Prism::DefNode then names.concat([define(node, frame)&.last].compact)
        when Prism::CallNode then names.concat(macro(node, frame).map(&:last)) if node.receiver.nil?
        end
        names.map { [singleton, _1] }
      end

      # A visibility call on a method the class does not define itself,
      # such as an inherited one, leaves the class's own methods as they are.
      # @rbs builder: Builder
      # @rbs key: [bool, String]
      # @rbs visibility: String
      #: (Builder, [bool, String], String) -> void
      def set_visibility(builder, key, visibility)
        method = builder.defined[key] or return
        builder.defined[key] = method.with(visibility: visibility)
      end

      # Readers take nothing and writers one value, which Ruby leaves
      # unnamed. A name that is not a literal is not settled, and a literal
      # true or false is attr's old way to ask for a writer.
      # @rbs name: Symbol
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (Symbol, Array[Prism::Node], Frame) -> Array[[bool, String]]
      def attributes(name, arguments, frame)
        return [] if arguments.any? { _1.is_a?(Prism::TrueNode) || _1.is_a?(Prism::FalseNode) }

        arguments.filter_map { literal(_1) }.flat_map do |attribute|
          methods = [] #: Array[[String, Array[Facts::Parameter]]]
          methods << [attribute, []] unless name == :attr_writer
          methods << ["#{attribute}=", [Facts::Parameter.new(kind: "req", name: nil)]] if %i[attr_writer attr_accessor].include?(name)
          methods.map do |method, parameters|
            @attribute_writers << ["::#{frame.builder.name}", "@#{attribute}"] unless frame.singleton || parameters.empty?
            put(frame.builder, frame.singleton, method, frame.visibility, parameters, [parameters.empty? ? :reader : :writer, attribute])
            [frame.singleton, method]
          end
        end
      end

      # Active Support's delegate, which every Rails app has: a method per
      # name that forwards its arguments, public whatever visibility is
      # around it unless private: true says so, named with the prefix the
      # options give. Options the text does not settle define nothing.
      # @rbs arguments: Array[Prism::Node]
      # @rbs frame: Frame
      #: (Array[Prism::Node], Frame) -> Array[[bool, String]]
      def delegated(arguments, frame)
        options = arguments.last
        return [] unless options.is_a?(Prism::KeywordHashNode)

        given = {} #: Hash[String, Prism::Node]
        options.elements.each do |pair|
          return [] unless pair.is_a?(Prism::AssocNode) && (key = literal(pair.key))

          given[key] = pair.value
        end
        written = arguments[0...-1].to_a
        names = written.filter_map { literal(_1) }
        to = given["to"]&.then { literal(_1) }
        return [] if names.empty? || names.size != written.size || to.nil?

        prefix =
          case (value = given["prefix"])
          when nil, Prism::FalseNode, Prism::NilNode then ""
          when Prism::TrueNode then to.match?(/\A[a-z_]/) ? "#{to}_" : (return [])
          else literal(value)&.then { "#{_1}_" } or return []
          end
        visibility =
          case given["private"]
          when nil, Prism::FalseNode, Prism::NilNode then "public"
          when Prism::TrueNode then "private"
          else return []
          end
        allow_nil =
          case given["allow_nil"]
          when nil, Prism::FalseNode, Prism::NilNode then false
          when Prism::TrueNode then true
          end
        names.map do |name|
          method = "#{prefix}#{name}"
          parameters = method.end_with?("=") ? [Facts::Parameter.new(kind: "req", name: "arg")] : FORWARDING
          put(frame.builder, frame.singleton, method, visibility, parameters, [:delegate, method, name, to, allow_nil])
          [frame.singleton, method]
        end
      end

      # An alias is a copy of the method as it is now, with its visibility.
      # The method of a superclass or a library is not in the text, so an
      # alias of one is not settled.
      # @rbs new_name: Prism::Node
      # @rbs old_name: Prism::Node
      # @rbs frame: Frame
      #: (Prism::Node, Prism::Node, Frame) -> [bool, String]?
      def alias_of(new_name, old_name, frame)
        added = literal(new_name) or return nil
        builder = frame.builder
        key = [frame.singleton, literal(old_name).to_s] #: [bool, String]
        method = builder.defined[key] or return nil
        target = [frame.singleton, added] #: [bool, String]
        origin = builder.origins.fetch(key)
        # In a class, an alias of the definition the name already has changes
        # nothing, not even the visibility it has now; a module replaces it.
        unchanged = (builder.kind == "class" || frame.singleton) && builder.origins[target] == origin
        put(builder, frame.singleton, added, method.visibility, method.parameters, origin) unless unchanged
        target
      end

      # @rbs name: String?
      # @rbs frame: Frame
      #: (String?, Frame) -> void
      def remove(name, frame)
        return unless name

        frame.builder.defined.delete([frame.singleton, name])
        frame.builder.origins.delete([frame.singleton, name])
      end

      # @rbs node: Prism::Node?
      #: (Prism::Node?) -> String?
      def literal(node)
        case node
        when Prism::SymbolNode, Prism::StringNode then node.unescaped
        end
      end
    end
  end
end

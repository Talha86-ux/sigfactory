# frozen_string_literal: true
# rbs_inline: enabled

require_relative "literal"
require "prism"
require_relative "closed_world"
require_relative "outline"
require "set"

module Sigfactory
  # The defs whose body may not be the method a call reaches, because the
  # checked texts define the same name on the same owner another way:
  # another def, define_method, an attribute macro, an alias, or a removal.
  # Ruby keeps the definition that runs last, and the checker types every
  # def body as if it were the one. Pure: texts in, places of defs out. It
  # reads only what the texts write; it knows no load order, so another
  # file's definition always counts.
  module Redefined
    # Calls that define the names their arguments give.
    DEFINERS = %i[define_method attr_reader attr_writer attr_accessor attr alias_method remove_method undef_method].freeze #: Array[Symbol]
    SENDS = ClosedWorld::SENDS #: Array[Symbol]
    BODIES = ClosedWorld::BODIES #: Array[Symbol]
    EVALS = ClosedWorld::STRING_EVALS #: Array[Symbol]
    # The calls that put a module's methods ahead of a class's own:
    # `Box.prepend(M)`, and `M.prepend_features(Box)`, which prepend runs.
    PREPENDERS = %i[prepend prepend_features].freeze #: Array[Symbol]
    # A singleton definition on a receiver the texts do not name may be on
    # any object, and an object's singleton class answers ahead of its
    # class's instance methods: such a definition is on either side.
    # @rbs owners: Array[String]?
    # @rbs singleton: bool?
    #: (Array[String]?, bool?) -> bool?
    def self.side(owners, singleton) = owners.nil? && singleton == true ? nil : singleton

    # Calls an object answers itself that put a method ahead of its class's.
    OBJECT_DEFINERS = %i[define_singleton_method extend].freeze #: Array[Symbol]

    # Calls whose block runs later on a class the text does not name, as a
    # concern's included block runs on each class that includes it.
    HOOKS = %i[included prepended extended inherited class_methods].freeze #: Array[Symbol]
    # Active Support's and Active Model's macros, with the names each
    # defines for a name it is given ("%s").
    MACROS = {
      class_attribute: %w[%s %s= %s?],
      cattr_accessor: %w[%s %s=], mattr_accessor: %w[%s %s=], cattr_reader: %w[%s], mattr_reader: %w[%s],
      cattr_writer: %w[%s=], mattr_writer: %w[%s=],
      thread_cattr_accessor: %w[%s %s=], thread_mattr_accessor: %w[%s %s=], thread_cattr_reader: %w[%s], thread_mattr_reader: %w[%s],
      thread_cattr_writer: %w[%s=], thread_mattr_writer: %w[%s=],
      attr_internal: %w[%s %s=], attr_internal_accessor: %w[%s %s=], attr_internal_reader: %w[%s], attr_internal_writer: %w[%s=],
      attribute: %w[%s %s= %s? %s_before_type_cast %s_was %s_changed?],
      delegate_missing_to: %w[method_missing respond_to_missing?]
    }.freeze #: Hash[Symbol, Array[String]]
    # The macros that define on the class and on its instances.
    BOTH_SIDES = MACROS.keys.grep(/\A(?:class_attribute|(?:thread_)?[cm]attr_)/).freeze #: Array[Symbol]
    METHOD_OBJECTS = ClosedWorld::METHOD_OBJECTS #: Array[Symbol]

    # Whether a name may be one that defines, runs code, or hands on a
    # name: a definer, an eval, a send, or a method object.
    # @rbs name: String | Regexp
    #: (String | Regexp) -> bool
    def self.runs?(name)
      every = [*DEFINERS, :define_singleton_method, :module_function, *BODIES, *EVALS, *SENDS, *METHOD_OBJECTS, *PREPENDERS].map(&:to_s)
      name.is_a?(Regexp) ? every.any? { name.match?(_1) } : every.include?(name)
    end

    # Whether an argument list may hand an eval a string of code: any
    # argument but a literal that is not a string. A local, a call, or a
    # constant may hold a string.
    # @rbs arguments: Array[Prism::Node]
    #: (Array[Prism::Node]) -> bool
    def self.code?(arguments)
      arguments.any? do |argument|
        !(argument.is_a?(Prism::SymbolNode) || argument.is_a?(Prism::IntegerNode) || argument.is_a?(Prism::FloatNode) ||
          argument.is_a?(Prism::NilNode) || argument.is_a?(Prism::TrueNode) || argument.is_a?(Prism::FalseNode) || own_text?(argument))
      end
    end

    # Whether a literal string, run as code, can reach no class but the
    # one it runs on: it parses, and names no constant, opens no class or
    # module, defines on no named object, calls nothing on a receiver, and
    # calls no runner, which could take a name or a string of its own.
    # @rbs argument: Prism::Node
    #: (Prism::Node) -> bool
    def self.own_text?(argument)
      return false unless argument.is_a?(Prism::StringNode)

      parsed = Prism.parse(argument.unescaped)
      return false unless parsed.success?

      nodes = [parsed.value] #: Array[Prism::Node]
      nodes.each do |node|
        nodes.concat(node.compact_child_nodes)
        case node
        when Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode, Prism::ConstantReadNode, Prism::ConstantPathNode,
             Prism::XStringNode, Prism::InterpolatedXStringNode, Prism::ForwardingSuperNode, Prism::SuperNode, Prism::YieldNode
          return false
        when Prism::DefNode
          return false if node.receiver
        when Prism::CallNode
          return false if node.receiver || runs?(node.name.to_s) || node.block.is_a?(Prism::BlockArgumentNode)
        end
      end
      true
    end

    # Marks in a nesting for any owner and for none.
    ANY = "*" #: String
    NONE = "?" #: String
    # Calls that yield each element of a literal table to their block.
    EACH = %i[each each_with_index].freeze #: Array[Symbol]

    # One definition of a name. owners lists the names it may be on (a
    # relative constant may resolve in any enclosing namespace), or nil for
    # any owner; singleton is nil for either side; names lists the names
    # it may define, or nil for any. settled says that it runs in a class
    # body as the text loads, so its order in the file counts.
    # @rbs path: String
    # @rbs offset: Integer
    # @rbs line: Integer
    # @rbs owners: Array[String]?
    # @rbs singleton: bool?
    # @rbs names: Array[String | Regexp]?
    # @rbs label: String
    # @rbs settled: bool
    # @rbs def: bool
    Definition = Data.define(:path, :offset, :line, :owners, :singleton, :names, :label, :settled, :def)

    # Where a node sits: the namespaces around it, innermost last, the
    # side, whether it runs as the text loads, and the strings a block
    # parameter can hold where a literal table settles them. instance says
    # that self is an instance there, as in the body of an instance method,
    # where a definer called on self is the object's own method. own is
    # what self may be where the caller decides it, as in a class method,
    # which a subclass runs with itself as self, or in a module's instance
    # method, which `extend` makes any class's: nil for the namespace
    # around, else the owners, ANY alone for any. space says what the
    # namespace around makes of an instance method's self: "object" in a
    # class whose instances are no modules, "module" where they may be.
    # @rbs nesting: Array[String]
    # @rbs singleton: bool?
    # @rbs settled: bool
    # @rbs bound: Hash[Symbol, Array[String]]
    # @rbs instance: bool
    # @rbs own: Array[String]?
    # @rbs space: String
    Scope = Data.define(:nesting, :singleton, :settled, :bound, :instance, :own, :space)

    # What may set a local of a def or a block before a read of it: the
    # nodes that run code there (exposures), the places of its statements,
    # and whether a loop may run one of them again.
    # @rbs exposures: Array[Prism::Node]
    # @rbs statements: Array[[Integer, Integer]]
    # @rbs loops: bool
    Guard = Data.define(:exposures, :statements, :loops)

    # Every definition the texts make, by a def or another way, with the
    # owners and names it may reach (nil for any).
    # @rbs texts: Hash[String, String]
    #: (Hash[String, String]) -> Array[Definition]
    def self.definitions(texts)
      trees = [] #: Array[[String, Prism::Node]]
      texts.each do |path, text|
        result = Prism.parse(text)
        trees << [path, result.value] if result.success?
      end
      tables = tables(trees.map(&:last))
      # The methods that run text as code by a name other than eval's, as
      # runners: an alias or a method object of one runs code too.
      templates = templates(trees)
      code = CODE_RUNNERS + (templates.nil? || !templates.empty? ? TEMPLATE_RUNNERS : [])
      # A walk reads the aliases of runners the walk before it found, until
      # a walk finds no new one.
      aliases = {} #: Hash[Symbol | Regexp, Symbol]
      procs = runner_objects?(trees.map(&:last))
      found = [] #: Array[Definition]
      hierarchy = Hierarchy.new(trees.map(&:last))
      prepends = [] #: Array[[Definition, Array[String]?]]
      assigned = assigned_constants(trees.map(&:last))
      walks = 0
      loop do
        walks += 1
        found = runners(trees, templates)
        pairs = [] #: Array[[Array[String | Regexp]?, Array[String | Regexp]? | Symbol]]
        prepends = []
        trees.each { |path, tree| Walk.new(path, tables, found, hierarchy, nil, aliases, pairs, prepends, assigned, code).visit(tree, Scope.new(nesting: [], singleton: false, settled: true, bound: {}, instance: false, own: nil, space: "object")) }
        seen = alias_map(pairs, procs, code)
        break if seen == aliases || walks == 5

        # Aliases of aliases that four walks did not settle may be any.
        aliases = walks == 4 ? { WILD => WILD } : seen
      end
      prepended(found, prepends, hierarchy)
    end

    # The place of each def ("path", line) that another definition may
    # replace, with the reason. With static, only the definitions the text
    # settles count: one whose names or owners it leaves open (a computed
    # name, a string of code, a send, method object, or alias that may be
    # any runner, a receiver it does not name) is taken to define nothing.
    # That is the static hypothesis: the defs a static reading of the
    # source finds are the ones that answer at run time. The caller records
    # it beside every type it gives under it.
    # @rbs texts: Hash[String, String]
    # @rbs static: bool
    #: (Hash[String, String], ?static: bool) -> Hash[[String, Integer], String]
    def self.places(texts, static: false)
      found = definitions(texts)
      reasons = {} #: Hash[[String, Integer], String]
      found.select(&:def).each do |mine|
        other = found.find { |each| !each.equal?(mine) && !(static && open?(each)) && same?(mine, each) && !before?(each, mine) }
        next unless other

        why = other.def ? "a def at #{other.path}:#{other.line} defines it again" : "#{other.label} at #{other.path}:#{other.line} may replace it"
        reasons[[mine.path, mine.line]] ||= why
      end
      reasons
    end

    # The definitions with the names of each prepend: the instance methods
    # the texts define on the module it names, or any name where it names
    # a module the texts do not define, one that mixes in another, or one
    # that a definition of any name may reach. With static, the mixins and
    # definitions the texts leave open count for nothing, as the static
    # hypothesis takes them.
    # @rbs found: Array[Definition]
    # @rbs prepends: Array[[Definition, Array[String]?]]
    # @rbs hierarchy: Hierarchy
    # @rbs static: bool
    #: (Array[Definition], Array[[Definition, Array[String]?]], Hierarchy, ?static: bool) -> Array[Definition]
    def self.prepended(found, prepends, hierarchy, static: false)
      named = prepends.to_h do |definition, modules|
        own = modules && hierarchy.own_modules(modules, static:)
        held = own && found.select { |each| each.singleton != true && each.owners&.any? { own.include?(_1) } }
        # With static, a definition whose names are open defines nothing.
        held = held.reject { !_1.def && _1.names.nil? } if held && static
        names = held && !held.any? { _1.names.nil? } ? held.flat_map { _1.names || [] }.uniq : nil
        [definition.object_id, names]
      end
      found.map { |each| named.key?(each.object_id) ? each.with(names: named[each.object_id]) : each }
    end

    # Whether a definition leaves its names or its owners open, so only
    # what runs can say what it defines.
    # @rbs definition: Definition
    #: (Definition) -> bool
    def self.open?(definition) = !definition.def && (definition.names.nil? || definition.owners.nil?)

    # The visibility calls a new module's block may make beside its defs:
    # they change no name the module answers.
    VISIBILITY = %i[private public protected].freeze #: Array[Symbol]

    # The locals of a text that hold a module `Module.new` made from a
    # block of plain defs, each with the names of those defs. A prepend of
    # one puts only those names ahead, wherever it runs. A local counts
    # only where the text writes it once and reads it only as the argument
    # of a mixin, so nothing else can reach the module to add a method,
    # and not where the text may set a local by name (binding, eval).
    # @rbs tree: Prism::Node
    #: (Prism::Node) -> Hash[Symbol, Array[String]]
    def self.new_modules(tree)
      writes = Hash.new(0) #: Hash[Symbol, Integer]
      made = {} #: Hash[Symbol, Array[String]?]
      bad = Set.new #: Set[Symbol]
      open = false
      stack = [[tree, nil, nil]] #: Array[[Prism::Node, Prism::Node?, Prism::Node?]]
      while (entry = stack.pop)
        node, parent, above = entry
        case node
        when Prism::LocalVariableWriteNode
          writes[node.name] += 1
          made[node.name] = new_module_names(node.value)
        when Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode,
             Prism::LocalVariableTargetNode, Prism::RequiredParameterNode, Prism::OptionalParameterNode,
             Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode, Prism::RestParameterNode,
             Prism::KeywordRestParameterNode, Prism::BlockParameterNode, Prism::BlockLocalVariableNode
          name = node.name
          writes[name] += 2 if name
        when Prism::LocalVariableReadNode
          # Only right under the arguments of include, prepend, or extend.
          mixed = parent.is_a?(Prism::ArgumentsNode) && above.is_a?(Prism::CallNode) && %i[include prepend extend].include?(above.name)
          bad << node.name unless mixed
        when Prism::CallNode
          open = true if %i[binding local_variable_set eval].include?(node.name)
        end
        node.compact_child_nodes.each { stack << [_1, node, parent] }
      end
      return {} if open

      made.filter_map { |name, names| [name, names] if names && writes[name] == 1 && !bad.include?(name) }.to_h
    end

    # The names of the defs of a `Module.new` block that holds only plain
    # defs and visibility calls, or nil for any other value.
    # @rbs value: Prism::Node
    #: (Prism::Node) -> Array[String]?
    def self.new_module_names(value)
      return unless value.is_a?(Prism::CallNode) && value.name == :new && value.arguments.nil?
      return unless (receiver = value.receiver) && %w[Module ::Module].include?(Outline.written(receiver))

      block = value.block
      return [] if block.nil?
      return unless block.is_a?(Prism::BlockNode) && block.parameters.nil?

      body = block.body
      none = [] #: Array[Prism::Node]
      statements = body.nil? ? none : (body.is_a?(Prism::StatementsNode) ? body.body : nil)
      return if statements.nil?

      names = [] #: Array[String]
      statements.each do |statement|
        if statement.is_a?(Prism::DefNode) && statement.receiver.nil? && !nests_def?(statement.body)
          names << statement.name.to_s
        elsif statement.is_a?(Prism::CallNode) && statement.receiver.nil? && VISIBILITY.include?(statement.name) && statement.block.nil? &&
              (statement.arguments.nil? || statement.arguments&.arguments&.all? { _1.is_a?(Prism::SymbolNode) })
          next
        else
          return
        end
      end
      names
    end

    # Whether a def's body holds a def or a class body, which define on
    # whatever self is when the method runs.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> bool
    def self.nests_def?(node)
      return false if node.nil?
      return true if node.is_a?(Prism::DefNode) || node.is_a?(Prism::SingletonClassNode)

      node.compact_child_nodes.any? { nests_def?(_1) }
    end

    # Kernel#load runs a file as code, and a template's methods run its
    # text as Ruby where the texts name a template class (ERB's, Erubi's).
    CODE_RUNNERS = %i[load].freeze #: Array[Symbol]
    TEMPLATE_RUNNERS = %i[result run result_with_hash def_method def_class def_module].freeze #: Array[Symbol]
    TEMPLATES = /\b(?:ERB|Erubi|Erubis)\b/ #: Regexp

    # The calls that run text as Ruby by a name other than eval's, each a
    # definition of any name on any owner: an instruction sequence's eval
    # (`RubyVM::InstructionSequence.compile(text).eval`), a template's
    # result, run, or def_method where the texts name a template class, and
    # a `load` of a path the text does not settle (Kernel#load, which
    # Marshal's load is not), which runs a file again each time, and may
    # run one that no text is, as a script; each by a send of its literal
    # name too. A require loads a library file once: one of the texts is
    # read where it is, and another is code outside the texts, which no
    # rule here reads.
    # templates is what Redefined.templates gives: nil where any receiver
    # may hold a template.
    # @rbs trees: Array[[String, Prism::Node]]
    # @rbs templates: Hash[String, Array[Symbol]]?
    #: (Array[[String, Prism::Node]], Hash[String, Array[Symbol]]?) -> Array[Definition]
    def self.runners(trees, templates)
      found = [] #: Array[Definition]
      trees.each do |path, tree|
        nodes = [tree] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          next unless node.is_a?(Prism::CallNode)

          arguments = node.arguments&.arguments || []
          name = node.name
          # A send of a literal name is the call of that name.
          sent = ""
          if %i[send __send__ public_send].include?(name) && (literal = literal_name(arguments.first))
            sent = "#{name} of "
            name = literal
            arguments = arguments.drop(1)
          end
          label = case name
                  when :eval then "eval of an instruction sequence" if arguments.empty? && node.receiver
                  when :result, :run, :result_with_hash, :def_method, :def_class, :def_module then "#{name} of a template" if template?(node.receiver, templates, path)
                  when :load then "load of a computed path" if kernel?(node.receiver) && computed?(arguments.first)
                  end
          next unless label

          found << Definition.new(path:, offset: node.location.start_offset, line: node.location.start_line, owners: nil, singleton: nil,
                                  names: nil, label: "#{sent}#{label}", settled: false, def: false)
        end
      end
      found
    end

    # Whether a receiver may hold a template: any receiver where templates
    # is nil, else a template made in place (`ERB.new(text)`) or a local
    # of the file that only ever holds one.
    # @rbs receiver: Prism::Node?
    # @rbs templates: Hash[String, Array[Symbol]]?
    # @rbs path: String
    #: (Prism::Node?, Hash[String, Array[Symbol]]?, String) -> bool
    def self.template?(receiver, templates, path)
      return false if receiver.nil?
      return true if templates.nil?

      made?(receiver) || receiver.is_a?(Prism::LocalVariableReadNode) && (templates[path] || []).include?(receiver.name)
    end

    # Whether a node makes a template: `new` on a template class.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> bool
    def self.made?(node)
      node.is_a?(Prism::CallNode) && node.name == :new && !(receiver = node.receiver).nil? &&
        TEMPLATE_CLASSES.include?(Outline.written(receiver).to_s.delete_prefix("::"))
    end

    # The calls on a template that hand it to no other code: its runners
    # and the setters of where its text came from, directly or by a send
    # of the literal name. Any other, as `dup` or `tap`, may pass it on.
    TEMPLATE_USES = %i[filename= lineno= location= src encoding].freeze #: Array[Symbol]

    # @rbs call: Prism::CallNode
    #: (Prism::CallNode) -> bool
    def self.template_use?(call)
      name = call.name
      if %i[send __send__ public_send].include?(name)
        literal = literal_name(call.arguments&.arguments&.first)
        return false unless literal

        name = literal
      end
      (TEMPLATE_RUNNERS + TEMPLATE_USES).include?(name) && call.block.nil?
    end

    # The template classes whose objects run their text as Ruby.
    TEMPLATE_CLASSES = %w[ERB Erubi::Engine Erubis::Eruby].freeze #: Array[String]

    # Where the texts hold templates: for each file that makes one, the
    # locals that hold one, or nil where a template may reach a receiver
    # the texts do not follow. A file follows a template only where every
    # name of a template class in it is ERB::Util, whose helpers escape
    # text and run none, or a `new` whose template is the receiver of a
    # call or the value of a local that is read only as the receiver of
    # calls. Any other mention, as a subclass, a constant held in a value,
    # or the class's name in a string or a comment, may hand a template to
    # any receiver.
    # @rbs trees: Array[[String, Prism::Node]]
    #: (Array[[String, Prism::Node]]) -> Hash[String, Array[Symbol]]?
    def self.templates(trees)
      found = {} #: Hash[String, Array[Symbol]]
      trees.each do |path, tree|
        total = tree.slice.scan(TEMPLATES).size
        next if total.zero?

        seen = 0
        locals = [] #: Array[Symbol]
        reads = [] #: Array[[Prism::LocalVariableReadNode, Prism::Node?]]
        stack = [[tree, nil, nil]] #: Array[[Prism::Node, Prism::Node?, Prism::Node?]]
        while (entry = stack.pop)
          node, parent, above = entry
          reads << [node, parent] if node.is_a?(Prism::LocalVariableReadNode)
          if (node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)) && !parent.is_a?(Prism::ConstantPathNode) &&
             (written = Outline.written(node).to_s.delete_prefix("::")).match?(TEMPLATES)
            seen += node.slice.scan(TEMPLATES).size
            next if written == "ERB::Util" || written.start_with?("ERB::Util::")
            return nil unless parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node) && made?(parent)

            if above.is_a?(Prism::CallNode) && above.receiver.equal?(parent) && template_use?(above)
              found[path] ||= []
            elsif above.is_a?(Prism::LocalVariableWriteNode) && above.value.equal?(parent)
              locals << above.name
              found[path] ||= []
            else
              return nil
            end
            next
          end
          node.compact_child_nodes.each { stack << [_1, node, parent] }
        end
        # A name the walk did not account for is in a string or a comment.
        return nil unless seen == total

        reads.each do |read, parent|
          next unless locals.include?(read.name)
          return nil unless parent.is_a?(Prism::CallNode) && parent.receiver.equal?(read) && template_use?(parent)
        end
        (found[path] ||= []).concat(locals.uniq) unless locals.empty?
      end
      found
    end

    # Whether a call on receiver reaches Kernel#load, which is private:
    # with no receiver, on self, or on Kernel itself. Marshal's, YAML's,
    # and JSON's load read data, not code.
    # @rbs receiver: Prism::Node?
    #: (Prism::Node?) -> bool
    def self.kernel?(receiver)
      receiver.nil? || receiver.is_a?(Prism::SelfNode) ||
        (receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode)) && receiver.slice.delete_prefix("::") == "Kernel"
    end

    # Whether a path argument is one the text does not settle.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> bool
    def self.computed?(node) = !node.nil? && !node.is_a?(Prism::StringNode)

    # The name a literal symbol or string gives, else nil: a send of a
    # computed name is any call already, and bytes that are no valid text
    # name no method this reads.
    # @rbs node: Prism::Node?
    #: (Prism::Node?) -> Symbol?
    def self.literal_name(node)
      return unless node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)

      text = node.unescaped
      text.to_sym if text.valid_encoding?
    end

    # The methods that define, run code, or hand on a name to one that
    # does, by name: an alias of one of them is one too.
    RUNNERS = [*DEFINERS, :define_singleton_method, :module_function, *SENDS, *BODIES, *EVALS,
               *PREPENDERS, *METHOD_OBJECTS].uniq.freeze #: Array[Symbol]
    # The aliases' mark for a method that may be any of the runners, or
    # for every name where the alias's own name is not written.
    WILD = :* #: Symbol

    # The names the texts make aliases of a runner, on any class (Ruby
    # alike for `class Module; alias mf module_function; end`), each name,
    # or pattern where an interpolation writes it, with the runner it
    # stands for, or WILD where it may be any runner; WILD as a key makes
    # every call one, where the new name is not settled at all. pairs are
    # the new and old names each alias, alias_method, or define_method
    # passes, as the walk read them (nil for any). An old name of PROC is
    # a proc or a method object the text does not name, which is a runner
    # only where the texts may make a runner's method object (procs).
    # @rbs pairs: Array[[Array[String | Regexp]?, Array[String | Regexp]? | Symbol]]
    # @rbs procs: bool
    # @rbs code: Array[Symbol]
    #: (Array[[Array[String | Regexp]?, Array[String | Regexp]? | Symbol]], bool, ?Array[Symbol]) -> Hash[Symbol | Regexp, Symbol]
    def self.alias_map(pairs, procs, code = [])
      runners = (RUNNERS + code).map(&:to_s)
      found = {} #: Hash[Symbol | Regexp, Symbol]
      loop do
        size = found.size
        pairs.each do |new_names, old_names|
          none = [] #: Array[Symbol]
          stands = if old_names.is_a?(Array)
                     old_names.flat_map do |old|
                       if old.is_a?(Regexp)
                         runners.any? { old.match?(_1) } || found.keys.any? { !_1.is_a?(Regexp) && old.match?(_1.to_s) } ? [WILD] : none
                       else
                         runners.include?(old) ? [Literal.symbol(old)] : [lookup(found, Literal.symbol(old))].compact
                       end
                     end.uniq
                   elsif old_names.nil? || procs
                     [WILD]
                   else
                     none
                   end
          next if stands.empty?

          runner = stands.one? ? stands.first : WILD
          keys = new_names.nil? ? [WILD] : new_names.map { _1.is_a?(Regexp) ? _1 : Literal.symbol(_1.to_s) }
          keys.each { |key| found[key] = found.key?(key) && found[key] != runner ? WILD : runner }
        end
        break if found.size == size
      end
      found
    end

    # What a call of name runs, by the aliases: a runner, WILD, or nil.
    # @rbs aliases: Hash[Symbol | Regexp, Symbol]
    # @rbs name: Symbol
    #: (Hash[Symbol | Regexp, Symbol], Symbol) -> Symbol?
    def self.lookup(aliases, name)
      aliases[name] || aliases.find { |key, _| key.is_a?(Regexp) && key.match?(name.to_s) }&.last || aliases[WILD]
    end

    # The mark of an old name that is a proc or a method object.
    PROC = :proc #: Symbol

    # Whether the texts may make a method object or a proc of a runner: a
    # method object, a send, or a to_proc whose name is not a literal
    # other than a runner's.
    # @rbs trees: Array[Prism::Node]
    #: (Array[Prism::Node]) -> bool
    def self.runner_objects?(trees)
      literal = ->(node) { node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode) ? Literal.symbol(node.unescaped) : nil } #: ^(Prism::Node?) -> Symbol?
      runs = ->(node) { (held = literal.(node)).nil? || RUNNERS.include?(held) } #: ^(Prism::Node?) -> bool
      nodes = trees.dup
      nodes.any? do |node|
        nodes.concat(node.compact_child_nodes)
        next false unless node.is_a?(Prism::CallNode)

        arguments = node.arguments&.arguments || []
        case node.name
        when :method, :public_method, :instance_method, :singleton_method, :public_instance_method then ClosedWorld.method_object?(arguments) && runs.(arguments.first)
        when :to_proc then runs.(node.receiver)
        when :send, :public_send, :__send__
          first = literal.(arguments.first)
          first.nil? ? arguments.drop(1).any? { runs.(_1) } : (first == :to_proc || %i[method public_method instance_method singleton_method public_instance_method].include?(first) && ClosedWorld.method_object?(arguments.drop(1))) && runs.(arguments[1])
        else false
        end
      end
    end

# The constants some text writes with `=`, `||=`, or as a target, by
# their last name.
# @rbs trees: Array[Prism::Node]
#: (Array[Prism::Node]) -> Set[Symbol]
def self.assigned_constants(trees)
  found = Set.new #: Set[Symbol]
  nodes = trees.dup
  nodes.each do |node|
    nodes.concat(node.compact_child_nodes)
    case node
    when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantOperatorWriteNode, Prism::ConstantAndWriteNode, Prism::ConstantTargetNode
      found << node.name
    when Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathOperatorWriteNode, Prism::ConstantPathAndWriteNode
      (name = node.target.name) && found << name
    when Prism::ConstantPathTargetNode
      (name = node.name) && found << name
    end
  end
  found
end

    # The constants written once in all the texts, each to a frozen
    # literal array, by name. A constant written twice, anywhere,
    # settles nothing.
    # @rbs trees: Array[Prism::Node]
    #: (Array[Prism::Node]) -> Hash[Symbol, Prism::ArrayNode]
    def self.tables(trees)
      writes = {} #: Hash[Symbol, Array[Prism::Node]]
      trees.each do |tree|
        nodes = [tree] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          case node
          when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantOperatorWriteNode
            (writes[node.name] ||= []) << node.value
          when Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathOperatorWriteNode
            name = node.target.name
            (writes[name] ||= []) << node.value if name
          when Prism::ConstantTargetNode
            (writes[node.name] ||= []) << node
          end
        end
      end
      found = {} #: Hash[Symbol, Prism::ArrayNode]
      writes.each do |name, values|
        next unless values.one?

        # Only a frozen table: code anywhere may add a row to another.
        value = values.first
        next unless value.is_a?(Prism::CallNode) && value.name == :freeze && !value.arguments && !value.block

        table = value.receiver
        found[name] = table if table.is_a?(Prism::ArrayNode)
      end
      found
    end

    # @rbs mine: Definition
    # @rbs other: Definition
    #: (Definition, Definition) -> bool
    def self.same?(mine, other)
      return false unless other.singleton.nil? || mine.singleton == other.singleton

      names = other.names
      if names
        name = mine.names&.first
        return false unless name.is_a?(String)
        return false unless names.any? { |each| each.is_a?(Regexp) ? each.match?(name) : each == name }
      end
      owners = other.owners or return true
      (mine.owners || []).any? { owners.include?(_1) }
    end

    # An earlier definition in the same file that runs as the file loads
    # is replaced by the def, so the def stays the one Ruby keeps.
    # @rbs other: Definition
    # @rbs mine: Definition
    #: (Definition, Definition) -> bool
    def self.before?(other, mine)
      other.path == mine.path && other.settled && mine.settled && other.offset < mine.offset
    end

    # The namespace around a node: nil for any, where a block runs on
    # whatever class includes a concern, none where self is an object the
    # text does not show to be a class, and each a constant may name.
    # @rbs nesting: Array[String]
    #: (Array[String]) -> Array[String]?
    def self.here(nesting)
      return ["Object"] if nesting.empty?
      last = nesting.fetch(-1)
      return nil if last == ANY

      last == NONE ? [] : last.split("|")
    end

    # The parameters of a method_missing that may pass the missed call on
    # as it came: the name, the rest, and the keyword rest, none of them
    # written again in the body.
    # @rbs node: Prism::DefNode
    #: (Prism::DefNode) -> [Symbol, Symbol?, Symbol?]?
    def self.forwarded(node)
      return nil unless node.name == :method_missing

      parameters = node.parameters or return nil
      first = parameters.requireds.first
      return nil unless first.is_a?(Prism::RequiredParameterNode) && parameters.requireds.one? && parameters.optionals.empty? && parameters.posts.empty?

      rest = parameters.rest
      rest_name = rest.is_a?(Prism::RestParameterNode) ? rest.name : nil
      keywords = parameters.keyword_rest
      keywords_name = keywords.is_a?(Prism::KeywordRestParameterNode) ? keywords.name : nil
      held = [first.name, rest_name, keywords_name].compact
      nodes = [node.body].compact #: Array[Prism::Node]
      nodes.each do |each|
        nodes.concat(each.compact_child_nodes)
        case each
        when Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode,
             Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode, Prism::RequiredParameterNode,
             Prism::OptionalParameterNode, Prism::BlockLocalVariableNode
          return nil if held.include?(each.name)
        end
      end
      [first.name, rest_name, keywords_name]
    end

    # Whether a send passes on the missed call of the method_missing it is
    # in: its name, then its rest and keyword rest, spread.
    # @rbs forwarding: [Symbol, Symbol?, Symbol?]?
    # @rbs arguments: Array[Prism::Node]
    #: ([Symbol, Symbol?, Symbol?]?, Array[Prism::Node]) -> bool
    def self.passed_on?(forwarding, arguments)
      name, rest, keywords = forwarding || (return false)
      first = arguments.first
      return false unless first.is_a?(Prism::LocalVariableReadNode) && first.name == name

      arguments.drop(1).all? do |argument|
        case argument
        when Prism::SplatNode
          expression = argument.expression
          expression.is_a?(Prism::LocalVariableReadNode) && expression.name == rest
        when Prism::KeywordHashNode
          argument.elements.all? do |element|
            value = element.is_a?(Prism::AssocSplatNode) ? element.value : nil
            value.is_a?(Prism::LocalVariableReadNode) && value.name == keywords
          end
        else false
        end
      end
    end

    # The classes the texts define and what each inherits from, so a
    # definer whose self a subclass may be reaches the subclasses, and a
    # class whose instances may be modules is told apart.
    class Hierarchy
      # Calls that mix a module into a class or a module.
      MIXERS = %i[include prepend extend extend_object append_features prepend_features].freeze #: Array[Symbol]
      # The mixers that change only singleton classes.
      SINGLETON_MIXERS = %i[extend extend_object].freeze #: Array[Symbol]

      # @rbs @below: Hash[String, Array[String]]
      # @rbs @modules: Set[String]
      # @rbs @missing: Set[String]
      # @rbs @extended: Hash[String, Array[String]]
      # @rbs @lent: bool
      # @rbs @mixes: Hash[String, Array[String]]
      # @rbs @singleton: Integer
      # @rbs @pending: Array[[Symbol, Array[String], Array[String]]]
      # @rbs @depth: Integer
      # @rbs @defined: Set[String]
      # @rbs @mixed_into: Hash[String, Array[Array[String]]]
      # @rbs @unknown_into: Set[String]
      # @rbs @mixing_any: bool
      # @rbs @assigned: Set[String]

      # @rbs trees: Array[Prism::Node]
      #: (Array[Prism::Node]) -> void
      def initialize(trees)
        @below = {}
        supers = {} #: Hash[String, Array[String]]
        answering = Set.new #: Set[String]
        mixing = {} #: Hash[String, Array[String]]
        @extended = {}
        @lent = false
        @mixing_any = false
        @mixed_into = {}
        @unknown_into = Set.new
        @depth = 0
        @singleton = 0
        @pending = []
        defined = Set.new #: Set[String]
        trees.each { read(_1, [], supers, answering, mixing) }
        trees.each { defined_modules(_1, [], defined) }
        @defined = defined
        @assigned = Set.new
        nodes = trees.dup
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          case node
          when Prism::ConstantWriteNode, Prism::ConstantOrWriteNode, Prism::ConstantOperatorWriteNode, Prism::ConstantAndWriteNode, Prism::ConstantTargetNode
            @assigned << node.name.to_s
          when Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathOperatorWriteNode, Prism::ConstantPathAndWriteNode
            (name = node.target.name) && @assigned << name.to_s
          when Prism::ConstantPathTargetNode
            (name = node.name) && @assigned << name.to_s
          end
        end
        @pending.each { |name, targets, modules| targets.each { (@mixed_into[_1] ||= []) << modules } unless name == :extend }
        @mixes = {} #: Hash[String, Array[String]]
        @pending.each do |name, targets, modules|
          found = modules.select { defined.include?(_1) }
          # A constant that is no module the texts define may be any.
          @lent = true if found.empty?
          found.each { |each| (name == :extend ? (@extended[each] ||= []) : (@mixes[each] ||= [])).concat(targets) }
        end
        supers.each { |name, above| above.each { (@below[_1] ||= []) << name } }
        @modules = Set["Module", "Class"]
        # A class that inherits from Module or Class, at any depth.
        loop do
          grown = supers.select { |name, above| !@modules.include?(name) && above.any? { @modules.include?(_1) } }.keys
          break if grown.empty?

          @modules.merge(grown)
        end
        # A class that defines method_missing, includes a module that
        # does, or inherits from such a class.
        @missing = Set.new(answering)
        loop do
          grown = mixing.select { |name, mixed| !@missing.include?(name) && mixed.any? { @missing.include?(_1) } }.keys
          break if grown.empty?

          @missing.merge(grown)
        end
        @missing = Set.new(descendants(@missing.to_a))
      end

      # The classes and modules that extend one of the modules, with the
      # extenders of each module that includes it, or nil where an extend
      # the texts do not settle may lend it to any class, or a class whose
      # instances are modules includes it.
      # @rbs modules: Array[String]?
      #: (Array[String]?) -> Array[String]?
      def extenders(modules)
        return nil if @lent || modules.nil?

        reached = modules.dup
        found = [] #: Array[String]
        reached.each do |name|
          found |= @extended[name] || []
          (@mixes[name] || []).each do |includer|
            return nil if @modules.include?(includer)

            reached << includer unless reached.include?(includer)
          end
        end
        found
      end

      # The modules among the names that the texts define, with every module
      # the texts mix into one of them, or nil where one may hold methods the
      # texts do not show: a module the texts do not define, or one that a
      # mixin of a module the texts do not name, or on a receiver they do
      # not name, may reach. With static, those mixins are open definitions,
      # which the static hypothesis takes to mix in nothing.
      # @rbs names: Array[String]
      # @rbs static: bool
      #: (Array[String], ?static: bool) -> Array[String]?
      def own_modules(names, static: false)
        return nil if @mixing_any && !static

        reached = names.select { @defined.include?(_1) }
        return nil if reached.empty?

        reached.each do |name|
          return nil if @unknown_into.include?(name) && !static

          (@mixed_into[name] || []).each do |modules|
            found = modules.select { @defined.include?(_1) }
            return nil if found.empty?

            found.each { reached << _1 unless reached.include?(_1) }
          end
        end
        reached
      end

      # Whether some text writes a constant of the last name with `=`, so
      # the name may hold any class or module.
      # @rbs name: String
      #: (String) -> bool
      def assigned?(name) = @assigned.include?(name)

      # Whether an instance of one of the owners may answer a missing name.
      # @rbs owners: Array[String]?
      #: (Array[String]?) -> bool
      def missing?(owners)
        owners.nil? || owners.any? { @missing.include?(_1) }
      end

      # The owners and every class the texts derive from one of them.
      # @rbs owners: Array[String]
      #: (Array[String]) -> Array[String]
      def descendants(owners)
        found = owners.dup
        found.each { |each| (@below[each] || []).each { found << _1 unless found.include?(_1) } }
        found
      end

      # Whether an instance of one of the owners may be a module.
      # @rbs owners: Array[String]?
      #: (Array[String]?) -> bool
      def modules?(owners)
        owners.nil? || owners.any? { @modules.include?(_1) }
      end

      private

      # A call that mixes a module into a class or a module. Only the form
      # whose effect the texts prove counts: one written on self in a class
      # or module body, outside any method, block, or singleton class, that
      # names modules the texts define. Any other (a receiver, a send, a
      # method object, an alias of a module) may lend any module to any
      # class.
      # @rbs node: Prism::CallNode
      # @rbs nesting: Array[String]
      #: (Prism::CallNode, Array[String]) -> void
      def mix(node, nesting)
        name = node.name
        arguments = node.arguments&.arguments || []
        if Redefined::SENDS.include?(name) || Redefined::METHOD_OBJECTS.include?(name)
          first = arguments.first
          literal = first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode) ? Literal.symbol(first.unescaped) : nil
          if literal
            # extend reaches only singleton classes, never the instance
            # methods a prepend puts ahead.
            @lent = true if MIXERS.include?(literal)
            @mixing_any = true if MIXERS.include?(literal) && !SINGLETON_MIXERS.include?(literal)
          elsif !arguments.drop(1).all? { |each| Walk::LITERALS.any? { each.is_a?(_1) } }
            # A computed name may be extend, given a module it passes.
            @lent = @mixing_any = true
          end
          return
        end
        return unless MIXERS.include?(name)
        # A literal is no module (String#prepend takes one).
        return if !arguments.empty? && arguments.all? { |each| Walk::LITERALS.any? { each.is_a?(_1) } }

        receiver = node.receiver
        here = Redefined.here(nesting)
        unless (receiver.nil? || receiver.is_a?(Prism::SelfNode)) && @depth.zero? && @singleton.zero? && here && !arguments.empty?
          @lent = true
          # A mixin on a constant mixes into that one; any other receiver,
          # or self where the text does not settle it, may be any module.
          written = receiver && Outline.written(receiver)
          # `Box.singleton_class.prepend(M)` mixes into a singleton class,
          # which no module of the texts is.
          singleton_of = receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && receiver.receiver && Outline.written(receiver.receiver)
          if singleton_of
            nil
          elsif SINGLETON_MIXERS.include?(name)
            nil
          elsif !written
            @mixing_any = true
          elsif %i[append_features prepend_features].include?(name)
            # `N.append_features(M)` mixes N into M.
            arguments.each do |argument|
              target = Outline.written(argument)
              target ? candidates(target, nesting).each { (@mixed_into[_1] ||= []) << candidates(written, nesting) } : @mixing_any = true
            end
          elsif name != :extend
            targets = candidates(written, nesting)
            arguments.each do |argument|
              next if Walk::LITERALS.any? { argument.is_a?(_1) }

              module_name = Outline.written(argument)
              module_name ? targets.each { (@mixed_into[_1] ||= []) << candidates(module_name, nesting) } : @unknown_into.merge(targets)
            end
          end
          return
        end
        arguments.each do |argument|
          # A literal is no module (String#prepend takes one).
          next if Walk::LITERALS.any? { argument.is_a?(_1) }

          written = Outline.written(argument)
          unless written
            @lent = true
            @unknown_into.merge(here) unless name == :extend
            return
          end
          if %i[append_features prepend_features].include?(name)
            # `append_features(Box)` in M mixes M into Box.
            candidates(written, nesting).each { (@mixed_into[_1] ||= []) << here }
            next
          end
          @pending << [name, here, candidates(written, nesting)]
        end
      end

      # The modules the texts define, by full name.
      # @rbs node: Prism::Node
      # @rbs nesting: Array[String]
      # @rbs found: Set[String]
      #: (Prism::Node, Array[String], Set[String]) -> void
      def defined_modules(node, nesting, found)
        if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
          name = Outline.written(node.constant_path) or return
          full = if name.start_with?("::") then name.delete_prefix("::")
                 else nesting.empty? ? name : "#{nesting.last}::#{name}"
                 end
          found << full if node.is_a?(Prism::ModuleNode)
          node.compact_child_nodes.each { defined_modules(_1, nesting + [full], found) }
          return
        end
        node.compact_child_nodes.each { defined_modules(_1, nesting, found) }
      end

      # The names a constant may resolve to from where it is written.
      # @rbs written: String
      # @rbs nesting: Array[String]
      #: (String, Array[String]) -> Array[String]
      def candidates(written, nesting)
        return [written.delete_prefix("::")] if written.start_with?("::")

        ([""] + nesting.reject { [Redefined::ANY, Redefined::NONE].include?(_1) }).map { _1.empty? ? written : "#{_1}::#{written}" }
      end

      # @rbs node: Prism::Node
      # @rbs nesting: Array[String]
      # @rbs supers: Hash[String, Array[String]]
      # @rbs answering: Set[String]
      # @rbs mixing: Hash[String, Array[String]]
      #: (Prism::Node, Array[String], Hash[String, Array[String]], Set[String], Hash[String, Array[String]]) -> void
      def read(node, nesting, supers, answering, mixing)
        case node
        when Prism::ClassNode, Prism::ModuleNode
          name = Outline.written(node.constant_path) or return
          full = if name.start_with?("::") then name.delete_prefix("::")
                 else nesting.empty? ? name : "#{nesting.last}::#{name}"
                 end
          if node.is_a?(Prism::ClassNode) && (above = node.superclass)
            written = Outline.written(above)
            # A superclass the text does not name may be any class, Module
            # among them.
            candidates = if written.nil? then ["Module"]
                         elsif written.start_with?("::") then [written.delete_prefix("::")]
                         else ([""] + nesting).map { _1.empty? ? written : "#{_1}::#{written}" }
                         end
            supers[full] = (supers[full] || []) | candidates
          end
          statements = node.body
          body = statements.is_a?(Prism::StatementsNode) ? statements.body : [] #: Array[Prism::Node]
          body.each do |statement|
            answering << full if statement.is_a?(Prism::DefNode) && statement.name == :method_missing && !statement.receiver
            next unless statement.is_a?(Prism::CallNode) && statement.name == :include && !statement.receiver

            (statement.arguments&.arguments || []).each do |argument|
              written = Outline.written(argument)
              # A module the text does not name may answer a missing name.
              if written.nil?
                answering << full
                next
              end

              prefixes = written.start_with?("::") ? [""] : [""] + nesting + [full]
              bare = written.delete_prefix("::")
              (mixing[full] ||= []).concat(prefixes.map { _1.empty? ? bare : "#{_1}::#{bare}" })
            end
          end
          # A class or module body sets self again, even in a block.
          depth, singleton = @depth, @singleton
          @depth = @singleton = 0
          node.compact_child_nodes.each { read(_1, nesting + [full], supers, answering, mixing) }
          @depth, @singleton = depth, singleton
          return
        when Prism::SingletonClassNode
          # In `class << self` an include lends its module to the class.
          @singleton += 1
          node.compact_child_nodes.each { read(_1, nesting, supers, answering, mixing) }
          @singleton -= 1
          return
        when Prism::DefNode, Prism::BlockNode, Prism::LambdaNode
          # Inside a method or a block self is not the namespace around.
          @depth += 1
          node.compact_child_nodes.each { read(_1, nesting, supers, answering, mixing) }
          @depth -= 1
          return
        end
        mix(node, nesting) if node.is_a?(Prism::CallNode)
        node.compact_child_nodes.each { read(_1, nesting, supers, answering, mixing) }
      end
    end

    # One walk of one text.
    class Walk
      # @rbs @path: String
      # @rbs @tables: Hash[Symbol, Prism::ArrayNode]
      # @rbs @found: Array[Definition]
      # @rbs @at: Prism::Node?
      # @rbs @objects: Set[Symbol]
      # @rbs @hierarchy: Hierarchy
      # @rbs @forwarding: [Symbol, Symbol?, Symbol?]?
      # @rbs @guard: Guard
      # @rbs @guards: Hash[Symbol, Guard]
      # @rbs @module_function: bool
      # @rbs @aliases: Hash[Symbol | Regexp, Symbol]
      # @rbs @pairs: Array[[Array[String | Regexp]?, Array[String | Regexp]? | Symbol]]
      # @rbs @call: Prism::CallNode?
      # @rbs @prepends: Array[[Definition, Array[String]?]]
      # @rbs @pathed: Integer
      # @rbs @body: bool
      # @rbs @keys: Set[Integer]
      # @rbs @assigned: Set[Symbol]
      # @rbs @new_modules: Hash[Symbol, Array[String]]
      # @rbs @code: Array[Symbol]

      # at is the call whose string this walk reads, where each definition
      # is placed, none of them a def of the file's.
      # @rbs path: String
      # @rbs tables: Hash[Symbol, Prism::ArrayNode]
      # @rbs found: Array[Definition]
      # @rbs hierarchy: Hierarchy
      # @rbs at: Prism::Node?
      # @rbs aliases: Hash[Symbol | Regexp, Symbol]
      # @rbs pairs: Array[[Array[String | Regexp]?, Array[String | Regexp]? | Symbol]]
      # @rbs prepends: Array[[Definition, Array[String]?]]
      # @rbs assigned: Set[Symbol]
      # @rbs code: Array[Symbol]
      #: (String, Hash[Symbol, Prism::ArrayNode], Array[Definition], Hierarchy, ?Prism::Node?, ?Hash[Symbol | Regexp, Symbol], ?Array[[Array[String | Regexp]?, Array[String | Regexp]? | Symbol]], ?Array[[Definition, Array[String]?]], ?Set[Symbol], ?Array[Symbol]) -> void
      def initialize(path, tables, found, hierarchy, at = nil, aliases = {}, pairs = [], prepends = [], assigned = Set.new, code = [])
        @code = code
        @assigned = assigned
        @prepends = prepends
        @pathed = 0
        # Whether self is the class or module whose body is innermost, as
        # in a body inside a block, which still opens that class.
        @body = false
        @keys = Set.new
        @aliases = aliases
        @pairs = pairs
        @path = path
        @tables = tables
        @found = found
        @hierarchy = hierarchy
        @at = at
        @forwarding = nil
        @objects = Set.new
        @guard = Guard.new(exposures: [], statements: [], loops: false)
        @guards = {}
        @module_function = false
        @call = nil
        @new_modules = {}
      end

      # The bodies that `module_function` with no arguments changes the
      # defs of, from the call to the body's end.
      BODIES_OF_SCOPES = [Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode].freeze #: Array[singleton(Prism::Node)]

      # @rbs node: Prism::Node
      # @rbs scope: Scope
      #: (Prism::Node, Scope) -> void
      def visit(node, scope)
        return visit_node(node, scope) unless BODIES_OF_SCOPES.any? { node.is_a?(_1) }

        mode = @module_function
        @module_function = false
        begin
          visit_node(node, scope)
        ensure
          @module_function = mode
        end
      end

      # @rbs node: Prism::Node
      # @rbs scope: Scope
      #: (Prism::Node, Scope) -> void
      def visit_node(node, scope)
        # A string a call evaluates may read a local the text writes elsewhere.
        @new_modules = Redefined.new_modules(node) if node.is_a?(Prism::ProgramNode) && @at.nil?
        # The call the walk is at, which a read of a local is checked in.
        @call = node.is_a?(Prism::CallNode) ? node : nil
        # The name of a prepend as a value (a send, an alias, a method
        # object) is no shape the walk lists: it may prepend any module to
        # any class.
        # A hash key, as `prepend: true` of a callback, names an option.
        @keys << node.key.object_id if node.is_a?(Prism::AssocNode)
        if (node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)) && !@keys.include?(node.object_id) && Redefined::PREPENDERS.map(&:to_s).include?(node.unescaped)
          add(node, scope, nil, nil, nil, "#{node.unescaped} named as a value")
        end
        nesting = scope.nesting
        case node
        when Prism::ClassNode, Prism::ModuleNode
          name = Outline.written(node.constant_path)
          inner = if name.nil? then nesting + [Redefined::NONE]
                  elsif name.start_with?("::") then [name.delete_prefix("::")]
                  else nesting + [nesting.empty? ? name : "#{nesting.last}::#{name}"]
                  end
          classes = Redefined.here(inner)
          space = if node.is_a?(Prism::ModuleNode) then "extended"
                  elsif @hierarchy.modules?(classes) || @hierarchy.missing?(classes) then "module"
                  else "object"
                  end
          # A header written from the top (`class ::C`) leaves the scopes
          # around it out of the nesting, and one written as a path inside
          # another (`module Outer; class A::B`) names scopes Ruby does not
          # read constants in, so the nesting is not the lexical scope.
          path = node.constant_path
          pathed = path.is_a?(Prism::ConstantPathNode) && (path.parent.nil? || !nesting.empty?)
          @pathed += 1 if pathed
          body = @body
          @body = true
          node.compact_child_nodes.each { visit(_1, scope.with(nesting: inner, singleton: false, instance: false, own: nil, space:)) }
          @body = body
          @pathed -= 1 if pathed
          return
        when Prism::SingletonClassNode
          body = node.body
          owners = owners_of(node.expression, scope)
          if node.expression.is_a?(Prism::SelfNode)
            # In an instance method self is the object, whose singleton
            # class answers ahead of its class's instance methods.
            visit(body, scope.with(singleton: scope.instance ? nil : true, instance: false)) if body
          elsif body
            # `class << Box` opens Box's singleton class wherever it stands.
            in_body = @body
            @body = false
            visit(body, scope.with(nesting: nesting + [entry(owners)], singleton: Redefined.side(owners, true), settled: false, instance: false, own: nil, space: "module"))
            @body = in_body
          end
          return
        when Prism::DefNode
          receiver = node.receiver
          # `def Box.x` defines Box.x as `def self.x` in Box does. A def on
          # another object may be one on any class.
          owners = receiver.nil? || receiver.is_a?(Prism::SelfNode) ? Redefined.here(nesting) : owners_of(receiver, scope)
          place = @at || node
          @found << Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line,
                                   owners:, singleton: Redefined.side(owners, receiver.nil? ? scope.singleton : !(receiver.is_a?(Prism::SelfNode) && scope.instance) || nil),
                                   names: [node.name.to_s], label: @at ? "a def in a string" : "def", settled: scope.settled, def: @at.nil?)
          # After `module_function` with no arguments a def also copies
          # itself to the module, over a method of the module of its name.
          if @module_function && receiver.nil? && !scope.singleton
            @found << Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line,
                                     owners:, singleton: true, names: [node.name.to_s], label: "module_function before a def",
                                     settled: scope.settled, def: @at.nil?)
          end
          body = node.body
          if body
            forwarding, objects, guard, guards, mode = @forwarding, @objects, @guard, @guards, @module_function
            @module_function = false
            @forwarding = forwarded(node)
            @objects = objects(node)
            @guard = guard_of([node.parameters, body].compact, body)
            inner = inside(node, scope, owners)
            # A def's literal local is held to the def's guard.
            @guards = guards.merge(inner.bound.keys.to_h { [_1, @guard] })
            in_body = @body
            @body = false
            visit(body, inner)
            @body = in_body
            @forwarding = forwarding
            @objects = objects
            @guard = guard
            @guards = guards
            @module_function = mode
          end
          return
        when Prism::AliasMethodNode
          @pairs << [names(node.new_name, scope), names(node.old_name, scope)]
          add(node, scope, Redefined.here(nesting), scope.singleton, names(node.new_name, scope), "alias")
        when Prism::UndefNode
          node.names.each { add(node, scope, Redefined.here(nesting), scope.singleton, names(_1, scope), "undef") }
        when Prism::CallNode
          call(node, scope)
          receiver = node.receiver
          arguments = node.arguments
          block = node.block
          if Redefined::HOOKS.include?(node.name) && block && !receiver
            visit(block, scope.with(nesting: nesting + [Redefined::ANY], singleton: false, settled: false, instance: false, own: nil, space: "module"))
            return
          end
          # `send(:class_eval, ...)` runs as `class_eval(...)` does.
          called, given = sent(node)
          prepend(node, scope, receiver, given) if called == :prepend
          features(node, scope, receiver, given) if called == :prepend_features
          if Redefined::EVALS.include?(called) && (text = given.first)
            # A literal string is read as Ruby; any other may define any name.
            owners, side = called == :eval ? [Redefined.here(nesting), false] : body_owners(called, receiver, scope)
            # `eval` runs its text where it stands, the others on their receiver.
            inner = called == :eval ? nesting : nesting + [entry(owners)]
            parsed = Prism.parse(text.unescaped) if text.is_a?(Prism::StringNode)
            if parsed&.success?
              evaluated = called == :eval ? scope.with(settled: false) : scope.with(nesting: inner, singleton: side, settled: false, instance: false, own: nil, space: "module")
              place = @at || node
              # A string that loads or runs a template runs code too.
              # A string may read any local of the code around it, so where
              # the texts make a template any receiver in it may hold one.
              none = {} #: Hash[String, Array[Symbol]]
              Redefined.runners([[@path, parsed.value]], @code.include?(:result) ? nil : none).each do |each|
                @found << each.with(offset: place.location.start_offset, line: place.location.start_line)
              end
              Walk.new(@path, @tables, @found, @hierarchy, place, @aliases, @pairs, @prepends, @assigned, @code).visit(parsed.value, evaluated)
            else
              # Any other string may reopen any class (`class ::Other`) or
              # define on a named one (`def Other.x`), so it counts on every
              # owner, not only where it runs.
              add(node, scope, nil, nil, nil, "#{called} of a string")
            end
          end
          if Redefined::BODIES.include?(called) && block
            visit(receiver, scope) if receiver
            visit(arguments, scope) if arguments
            owners, side = body_owners(called, receiver, scope)
            inner = nesting + [entry(owners)]
            # A block it is passed (`&blk`) is written elsewhere, and its defs
            # define on the receiver any name.
            add(node, scope, owners, nil, nil, "#{called} of a block it is passed") if block.is_a?(Prism::BlockArgumentNode)
            visit(block, scope.with(nesting: inner, singleton: side, settled: false, instance: false, own: nil, space: "module"))
            return
          end
          table = table_of(receiver) if Redefined::EACH.include?(node.name)
          if table && block.is_a?(Prism::BlockNode)
            visit(receiver, scope) if receiver
            visit(arguments, scope) if arguments
            bound = bind(block, table)
            # A block parameter is the block's own local: only code the
            # block runs before the read may set it.
            guards = @guards
            inner = guard_of([block.parameters, block.body].compact, block.body)
            @guards = guards.merge(bound.keys.to_h { [_1, inner] })
            visit(block, scope.with(settled: false, bound: scope.bound.merge(bound)))
            @guards = guards
            return
          end
        when Prism::BlockNode, Prism::LambdaNode
          body = @body
          @body = false
          node.compact_child_nodes.each { visit(_1, scope.with(settled: false)) }
          @body = body
          return
        end
        node.compact_child_nodes.each { visit(_1, scope) }
      end

      private

      # @rbs node: Prism::CallNode
      # @rbs scope: Scope
      #: (Prism::CallNode, Scope) -> void
      def call(node, scope)
        name = node.name
        arguments = node.arguments&.arguments || []
        receiver = node.receiver
        side = scope.singleton #: bool?
        on_self = receiver.nil? || receiver.is_a?(Prism::SelfNode)
        # In an instance method self is the object, and a definer it calls
        # is the object's own method, not Module's. The object's own
        # definers still put a method ahead of its class's: a singleton
        # method, a module it extends, or a string it runs.
        if on_self && scope.instance
          if OBJECT_DEFINERS.include?(name)
            first = %i[define_singleton_method].include?(name) ? names(arguments.first, scope) : nil
            add(node, scope, Redefined.here(scope.nesting)&.then { @hierarchy.descendants(_1) }, false, first, "#{name} on the object")
          end
          return
        end

        # A call of an alias of a runner runs that runner; one of an alias
        # the texts do not settle may run any of them.
        original = Redefined.lookup(@aliases, name)
        if original
          # An alias of a method-object maker is read as the maker, which
          # hands out a callable of Module's that may be bound to any module.
          if original == Redefined::WILD || !(Redefined::DEFINERS + %i[define_singleton_method module_function] + Redefined::SENDS + Redefined::METHOD_OBJECTS).include?(original)
            # An alias of an eval runs a string, which may reopen any class.
            # An alias of one that runs a file or a template may define on any owner.
            owners = (original == Redefined::WILD || Redefined::EVALS.include?(original)) && Redefined.code?(arguments) || @code.include?(original) ? nil : (on_self ? Redefined.here(scope.nesting) : owners_of(receiver, scope))
            add(node, scope, owners, nil, nil, "#{name}, an alias of a definer")
            return
          end
          name = original
        end
        if Redefined::SENDS.include?(name)
          # method_missing passing the missed call on as it came: the
          # call is in the texts, where it counts on any owner.
          return if passed_on?(arguments)

          sent = names(arguments.first, scope)
          # A send of an eval, of another send, or of a method object runs
          # code or a name this call does not hold, so it may define any
          # name on the owners. A literal eval name is read where the walk
          # visits the call.
          # The method family returns a callable of the name it is passed.
          runners = (Redefined::BODIES + Redefined::EVALS + Redefined::SENDS + Redefined::METHOD_OBJECTS).map(&:to_s)
          literal = arguments.first.is_a?(Prism::SymbolNode) || arguments.first.is_a?(Prism::StringNode)
          if sent && !(literal && sent.all? { (Redefined::BODIES + Redefined::EVALS).map(&:to_s).include?(_1) }) &&
             sent.any? { |each| each.is_a?(Regexp) ? runners.any? { each.match?(_1) } : runners.include?(each) }
            # The name may be an eval of a string the text does not show,
            # which may reopen any class.
            # An unbound method of Module may be bound to any module.
            unbound = sent.any? { |each| %w[instance_method public_instance_method].any? { each.is_a?(Regexp) ? each.match?(_1) : each == _1 } }
            owners = Redefined.code?(arguments.drop(1)) || unbound ? nil : owners_of(receiver, scope)
            add(node, scope, owners, nil, nil, "#{name} of an eval or a send")
            return
          end
          definers = (Redefined::DEFINERS + %i[define_singleton_method module_function]).map(&:to_s)
          return if sent && sent.none? { |each| each.is_a?(Regexp) ? definers.any? { each.match?(_1) } : definers.include?(each) }

          method = sent&.one? ? sent.first : nil
          unless method.is_a?(String)
            # A name the text does not settle may call any of the definers,
            # which define only the names the call passes them.
            defined = node.block ? nil : passed_names(arguments.drop(1), scope)
            # The name may be `method` or `send`, which hand a definer they are
            # passed the names of a later call.
            defined = nil if defined&.any? { Redefined.runs?(_1) }
            if defined&.empty?
              # With no argument and no block the name may still be
              # `module_function`, which turns each later def into a method
              # of the module too.
              @module_function = true if arguments.one? && !node.block
              return
            end

            # The name may be an eval, which runs a string on any class.
            owners = defined.nil? && Redefined.code?(arguments.drop(1)) ? nil : owners_of(receiver, scope)
            # The name may be alias_method, which may make a runner of another.
            @pairs << [names(arguments[1], scope), names(arguments[2], scope)] if arguments.size > 2
            add(node, scope, owners, nil, defined, "#{name} of a computed name")
            return
          end
          name = Literal.symbol(method)
          arguments = arguments.drop(1)
        end
        if Redefined::METHOD_OBJECTS.include?(name)
          return unless ClosedWorld.method_object?(arguments)

          # A method object of a definer may be called anywhere, with any
          # name: `m = Box.method(:define_method); m.call(:x) { }`. One of
          # Module's instance methods may be bound to any module.
          held = names(arguments.first, scope)
          code = held&.any? { |each| each.is_a?(String) && @code.include?(each.to_sym) }
          if held.nil? || code || held.any? { Redefined.runs?(_1) }
            # A method object of alias_method may make a runner of any name.
            @pairs << [nil, nil] if held.nil? || held.include?("alias_method")
            # A method object of an eval runs a string on any class.
            evals = held.nil? || held.any? { |each| Redefined::EVALS.map(&:to_s).include?(each) || each.is_a?(Regexp) && Redefined::EVALS.any? { each.match?(_1.to_s) } }
            add(node, scope, %i[instance_method public_instance_method].include?(name) || evals || code ? nil : owners_of(receiver, scope), nil, nil, "#{name} of a definer")
          end
          return
        end
        if name == :module_function
          # Without arguments it turns each later def of the body into a
          # method of the module too; with them, it copies each named one.
          if arguments.empty?
            @module_function = true
          else
            named = arguments.map { names(_1, scope) }
            owners = on_self ? Redefined.here(scope.nesting) : owners_of(receiver, scope)
            add(node, scope, owners, true, named.all? ? named.flatten.compact : nil, "module_function")
          end
          return
        end
        return macro(node, scope, name, arguments) if Redefined::MACROS.key?(name) || name == :delegate || name == :alias_attribute
        # A module extended onto an object the texts do not name answers
        # ahead of the instance methods of the object's class, any name.
        if name == :extend && !on_self && owners_of(receiver, scope).nil?
          add(node, scope, nil, false, nil, "extend on an object")
          return
        end
        if name == :define_singleton_method
          side = true
        elsif !Redefined::DEFINERS.include?(name)
          return
        end
        if receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && !receiver.arguments
          owners = owners_of(receiver.receiver, scope)
          # An object's singleton class answers ahead of its class's
          # instance methods.
          side = (receiver.receiver.nil? || receiver.receiver.is_a?(Prism::SelfNode)) && scope.instance ? nil : true
        else
          owners = owners_of(receiver, scope)
        end
        # An alias, or a method made from a method object, may make a name
        # that runs a runner.
        @pairs << [names(arguments[0], scope), names(arguments[1], scope)] if name == :alias_method
        if %i[define_method define_singleton_method].include?(name)
          made = arguments[1] || (node.block.is_a?(Prism::BlockArgumentNode) ? node.block.expression : nil)
          # A method object names the method it holds; anything else may
          # hold any.
          if made
            held = case made
                   when Prism::CallNode then Redefined::METHOD_OBJECTS.include?(made.name) ? names(made.arguments&.arguments&.first, scope) : Redefined::PROC
                   when Prism::SymbolNode then [made.unescaped]
                   else Redefined::PROC
                   end
            @pairs << [names(arguments[0], scope), held]
          end
        end
        given = %i[alias_method define_method define_singleton_method].include?(name) ? arguments.first(1) : arguments
        given.each do |argument|
          written = names(argument, scope)
          if written && name == :attr_accessor
            written = written.flat_map { |each| each.is_a?(String) ? [each, "#{each}="] : [each, /#{each.source}=/] }
          elsif written && name == :attr_writer
            written = written.map { |each| each.is_a?(String) ? "#{each}=" : /#{each.source}=/ }
          end
          add(node, scope, owners, side, written, name.to_s)
        end
      end

      # A macro of Active Support or Active Model, on the owner the call's
      # receiver names, with the names its arguments give.
      # @rbs node: Prism::CallNode
      # @rbs scope: Scope
      # @rbs name: Symbol
      # @rbs arguments: Array[Prism::Node]
      #: (Prism::CallNode, Scope, Symbol, Array[Prism::Node]) -> void
      def macro(node, scope, name, arguments)
        owners = owners_of(node.receiver, scope)
        given = arguments.reject { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::HashNode) }
        last = arguments.last
        # Keywords come last.
        options = last.is_a?(Prism::KeywordHashNode) ? last : nil
        option = ->(key) do
          pair = options&.elements&.find { |each| each.is_a?(Prism::AssocNode) && each.key.is_a?(Prism::SymbolNode) && each.key.unescaped == key }
          pair.is_a?(Prism::AssocNode) ? pair.value : nil
        end #: ^(String) -> Prism::Node?
        case name
        when :delegate
          prefix = option.("prefix")
          to = option.("to")
          lead = case prefix
                 when nil, Prism::FalseNode then ""
                 when Prism::TrueNode then (each = names(to, scope)&.first).is_a?(String) ? "#{each.delete_prefix("@")}_" : nil
                 else (each = names(prefix, scope)&.first).is_a?(String) ? "#{each}_" : nil
                 end
          given.each do |argument|
            written = names(argument, scope)
            # A prefix the text does not spell can be any name before `_`.
            written = written&.map do |each|
              if lead.nil? then /\A.*_#{inner(each)}\z/
              elsif each.is_a?(String) then "#{lead}#{each}"
              else /\A#{Literal.pattern(lead)}#{inner(each)}\z/
              end
            end
            add(node, scope, owners, scope.singleton, written, "delegate")
          end
        when :alias_attribute
          written = names(given.first, scope)
          # The attribute's reader, writer, query, and the methods of its
          # changes all start with the new name.
          written = written&.map { |each| /\A#{inner(each)}/ }
          add(node, scope, owners, false, written, "alias_attribute")
        else
          forms = Redefined::MACROS.fetch(name)
          side = Redefined::BOTH_SIDES.include?(name) ? nil : scope.singleton
          (name == :delegate_missing_to ? [nil] : given).each do |argument|
            written = argument ? names(argument, scope) : [""]
            written = written&.flat_map do |each|
              forms.map do |form|
                pieces = form.split("%s", -1)
                each.is_a?(String) ? pieces.join(each) : /\A#{pieces.map { Literal.pattern(_1) }.join(inner(each))}\z/
              end
            end
            add(node, scope, owners, side, written, name.to_s)
          end
        end
      end

      # A name as a pattern to put inside another, with no anchors.
      # @rbs each: String | Regexp
      #: (String | Regexp) -> String
      def inner(each)
        each.is_a?(String) ? Literal.pattern(each) : each.source.delete_prefix("\\A").delete_suffix("\\z")
      end

      # The names a node can give as a method name: the strings of a
      # literal, of a table's column bound to a block parameter, or a
      # pattern of an interpolation's literal parts; nil for any.
      # @rbs node: Prism::Node?
      # @rbs scope: Scope
      #: (Prism::Node?, Scope) -> Array[String | Regexp]?
      def names(node, scope)
        case node
        when Prism::SymbolNode, Prism::StringNode then [node.unescaped]
        when Prism::LocalVariableReadNode
          held = scope.bound[node.name]
          guard = @guards[node.name]
          held && guard && unexposed?(node, guard) ? held : nil
        when Prism::InterpolatedSymbolNode, Prism::InterpolatedStringNode
          pieces = node.parts.map do |part|
            case part
            when Prism::StringNode then Literal.pattern(part.unescaped)
            when Prism::EmbeddedStatementsNode
              inner = part.statements&.body || []
              strings = inner.one? ? names(inner.first, scope) : nil
              strings&.all?(String) ? "(?:#{strings.map { Literal.pattern(_1.to_s) }.join("|")})" : ".*"
            else ".*"
            end
          end
          # Anchored at both ends, unlike the =~ of a bare pattern.
          [Regexp.new("\\A#{pieces.join}\\z")]
        end
      end

      # A prepend puts the module's methods ahead of every def of the
      # class, wherever the call stands, so it is a definition that is never
      # before a def (settled false). Its names wait for every text
      # (Redefined.places): here they are the modules it may name.
      # @rbs node: Prism::CallNode
      # @rbs scope: Scope
      # @rbs receiver: Prism::Node?
      # @rbs given: Array[Prism::Node]
      #: (Prism::CallNode, Scope, Prism::Node?, Array[Prism::Node]) -> void
      def prepend(node, scope, receiver, given)
        nesting = scope.nesting
        of = receiver.receiver if receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class
        singleton_class = receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class
        owners = if receiver.nil? || receiver.is_a?(Prism::SelfNode) then Redefined.here(nesting)
                 elsif singleton_class then of ? owners_of(of, scope) : Redefined.here(nesting)
                 else owners_of(receiver, scope)
                 end
        place = @at || node
        # Only two shapes name what they prepend to: a prepend on self in a
        # class or module body as the text loads, and one on a constant.
        # Any other may reach any class, and its module any name.
        on_self = (receiver.nil? || receiver.is_a?(Prism::SelfNode)) && (scope.settled || @body)
        on_constant = receiver.is_a?(Prism::ConstantReadNode) || receiver.is_a?(Prism::ConstantPathNode)
        # A constant some text assigns may hold another class or module, a
        # path through Object names the constant under another name, and a
        # header written as a path hides the lexical scopes.
        named = [receiver && Outline.written(receiver), *given.map { Outline.written(_1) }, *nesting].compact
        if named.any? { |each| each.match?(/\A(::)?Object::/) || @hierarchy.assigned?(each.split("::").last.to_s) }
          on_self = on_constant = false
        end
        # Under a header written as a path, self is still the class the
        # header opens, as for its defs, but a constant is not looked up
        # through the scopes the path names.
        on_constant = false if @pathed.positive?
        owners = nil unless on_self || on_constant || singleton_class
        # A receiver the text does not settle may be a singleton class, so
        # the prepend may reach either side.
        singleton = if singleton_class then true
                    elsif on_self then scope.singleton
                    elsif on_constant then false
                    end
        listed = (on_self || on_constant) && !singleton_class
        # A literal is no module, and String#prepend takes one: Module#prepend
        # refuses it.
        passed = !given.empty?
        given = given.reject { |argument| LITERALS.any? { argument.is_a?(_1) } }
        return if passed && given.empty?
        given.each do |argument|
          # A module made in this text from plain defs puts only their names
          # ahead, whatever it is prepended to.
          made = argument.is_a?(Prism::LocalVariableReadNode) ? @new_modules[argument.name] : Redefined.new_module_names(argument)
          if made
            @found << Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line, owners:,
                                     singleton:, names: made, label: "prepend of a new module", settled: false, def: false)
            next
          end
          written = Outline.written(argument)
          modules = if listed && written
                      written.start_with?("::") ? [written.delete_prefix("::")] : ([""] + nesting.reject { [Redefined::ANY, Redefined::NONE].include?(_1) || _1.include?("|") }).map { _1.empty? ? written : "#{_1}::#{written}" }
                    end
          definition = Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line, owners:,
                                      singleton:, names: nil, label: "prepend of #{written || "a module"}", settled: false, def: false)
          @found << definition
          @prepends << [definition, modules]
        end
        @found << Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line, owners:,
                                 singleton:, names: nil, label: "prepend", settled: false, def: false) if given.empty? || given.any? { _1.is_a?(Prism::SplatNode) }
      end

      # `M.prepend_features(Box)` prepends the receiver to the argument, as
      # `Box.prepend(M)` does.
      # @rbs node: Prism::CallNode
      # @rbs scope: Scope
      # @rbs receiver: Prism::Node?
      # @rbs given: Array[Prism::Node]
      #: (Prism::CallNode, Scope, Prism::Node?, Array[Prism::Node]) -> void
      def features(node, scope, receiver, given)
        # With no argument, the call raises and prepends nothing that counts.
        owners = given.empty? ? nil : owners_of(given.fetch(0), scope)
        nesting = scope.nesting
        written = receiver.nil? || receiver.is_a?(Prism::SelfNode) ? Redefined.here(nesting)&.first : Outline.written(receiver)
        modules = written && (written.start_with?("::") ? [written.delete_prefix("::")] : ([""] + nesting.reject { [Redefined::ANY, Redefined::NONE].include?(_1) || _1.include?("|") }).map { _1.empty? ? written : "#{_1}::#{written}" })
        place = @at || node
        definition = Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line, owners:,
                                    singleton: nil, names: nil, label: "prepend_features of #{written || "a module"}", settled: false, def: false)
        @found << definition
        @prepends << [definition, modules]
      end

      # The method a call runs and the arguments it gets: for a send of a
      # literal name, the named method with the arguments after the name.
      # @rbs node: Prism::CallNode
      #: (Prism::CallNode) -> [Symbol, Array[Prism::Node]]
      def sent(node)
        given = node.arguments&.arguments || []
        first = given.first
        return [node.name, given] unless Redefined::SENDS.include?(node.name)
        return [node.name, given] unless first.is_a?(Prism::SymbolNode) || first.is_a?(Prism::StringNode)

        [Literal.symbol(first.unescaped), given.drop(1)]
      end

      # The names a definer may define from the arguments a call passes it:
      # every argument that may be a name, as `attr_accessor` and
      # `undef_method` take each, with the writer `attr_writer` makes of it.
      # A value that is no name (a number, nil, a literal array or hash)
      # defines none, and nil means any name: a splat, forwarded
      # arguments, a value the text does not settle, a string, which
      # `class_eval` and its kin run as code, or a block, which they run.
      # @rbs arguments: Array[Prism::Node]
      # @rbs scope: Scope
      #: (Array[Prism::Node], Scope) -> Array[String | Regexp]?
      def passed_names(arguments, scope)
        found = [] #: Array[String | Regexp]
        arguments.each do |argument|
          case argument
          when Prism::IntegerNode, Prism::FloatNode, Prism::NilNode, Prism::TrueNode, Prism::FalseNode, Prism::ArrayNode,
               Prism::HashNode, Prism::KeywordHashNode, Prism::LambdaNode, Prism::RegularExpressionNode
            next
          when Prism::StringNode, Prism::InterpolatedStringNode, Prism::XStringNode, Prism::InterpolatedXStringNode, Prism::BlockArgumentNode
            return nil
          end
          written = names(argument, scope) or return nil
          found.concat(written.flat_map { |each| each.is_a?(String) ? [each, "#{each}="] : [each, Regexp.new("#{each.source.delete_suffix("\\z")}=\\z")] })
        end
        found
      end

      # The locals of a def that only ever hold literal names: each write of
      # the local in the def, its blocks included, is a symbol (a string may
      # be code that `class_eval` runs),
      # or a condition whose arms are. A local any other node writes (a
      # parameter, a multiple or operator write, a rescue, a match) binds
      # nothing, and a read counts only where no code may set it before.
      # @rbs node: Prism::DefNode
      #: (Prism::DefNode) -> Hash[Symbol, Array[String]]
      def literal_locals(node)
        bound = {} #: Hash[Symbol, Array[String]]
        unsettled = Set.new #: Set[Symbol]
        nodes = [node.parameters, node.body].compact #: Array[Prism::Node]
        nodes.each do |each|
          case each
          when Prism::DefNode then next
          when Prism::LocalVariableWriteNode
            values = literal_values(each.value)
            values ? (bound[each.name] = (bound[each.name] || []) | values) : unsettled << each.name
          when Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
               Prism::LocalVariableAndWriteNode, Prism::RequiredParameterNode, Prism::OptionalParameterNode,
               Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode, Prism::BlockLocalVariableNode
            unsettled << each.name
          when Prism::RestParameterNode, Prism::KeywordRestParameterNode, Prism::BlockParameterNode
            name = each.name
            unsettled << name if name
          end
          nodes.concat(each.compact_child_nodes)
        end
        bound.reject { unsettled.include?(_1) }
      end

      # The names a value may be, where every value it ends with is a literal.
      # @rbs node: Prism::Node?
      #: (Prism::Node?) -> Array[String]?
      def literal_values(node)
        case node
        when Prism::SymbolNode then [node.unescaped]
        when Prism::ParenthesesNode
          body = node.body
          body.is_a?(Prism::StatementsNode) && body.body.one? ? literal_values(body.body.first) : nil
        when Prism::IfNode, Prism::UnlessNode
          arms = [node.statements, node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause]
          values = arms.map do |arm|
            arm = arm.statements if arm.is_a?(Prism::ElseNode)
            arm.is_a?(Prism::StatementsNode) && arm.body.one? ? literal_values(arm.body.first) : (arm.is_a?(Prism::IfNode) ? literal_values(arm) : nil)
          end
          values.all? ? values.flatten.uniq : nil
        end
      end

      # The scope of a def's body. A class method's self is the class or a
      # subclass that calls it, and `def Box.x` is Box's. An instance
      # method's self is an object in a class whose instances are no
      # modules, and any module where `extend` or a subclass of Module may
      # make it one.
      # @rbs node: Prism::DefNode
      # @rbs scope: Scope
      # @rbs owners: Array[String]?
      #: (Prism::DefNode, Scope, Array[String]?) -> Scope
      def inside(node, scope, owners)
        body = scope.with(singleton: false, settled: false, bound: literal_locals(node))
        if node.receiver || scope.singleton
          classes = owners && @hierarchy.descendants(owners)
          body.with(instance: false, own: classes || [Redefined::ANY])
        elsif scope.space == "object"
          body.with(instance: true, own: nil)
        elsif scope.space == "extended"
          # A module's instance method runs with self a class that extends
          # the module, where the texts say which.
          extenders = @hierarchy.extenders(Redefined.here(scope.nesting))
          body.with(instance: false, own: extenders ? @hierarchy.descendants(extenders) : [Redefined::ANY])
        else
          body.with(instance: false, own: [Redefined::ANY])
        end
      end

      # Through Redefined.forwarded, which PlainShadows reads too.
      # @rbs node: Prism::DefNode
      #: (Prism::DefNode) -> [Symbol, Symbol?, Symbol?]?
      def forwarded(node) = Redefined.forwarded(node)
      
      # @rbs arguments: Array[Prism::Node]
      #: (Array[Prism::Node]) -> bool
      def passed_on?(arguments) = Redefined.passed_on?(@forwarding, arguments)
      
      # The literals that are never a module: a definer called on one is
      # the object's own method, which it does not have.
      LITERALS = [
        Prism::ArrayNode, Prism::HashNode, Prism::StringNode, Prism::InterpolatedStringNode,
        Prism::SymbolNode, Prism::InterpolatedSymbolNode, Prism::IntegerNode, Prism::FloatNode, Prism::RationalNode,
        Prism::ImaginaryNode, Prism::RangeNode, Prism::RegularExpressionNode, Prism::InterpolatedRegularExpressionNode,
        Prism::NilNode, Prism::TrueNode, Prism::FalseNode, Prism::LambdaNode
      ].freeze #: Array[singleton(Prism::Node)]

      # The locals of a def that only ever hold a literal: each write of the
      # local in the def, its blocks included, is one. A local any other node
      # writes (a parameter, a multiple or operator write, a rescue, a
      # match), or a def that may write locals by name (binding, eval),
      # holds none.
      # @rbs node: Prism::DefNode
      #: (Prism::DefNode) -> Set[Symbol]
      def objects(node)
        held = Set.new #: Set[Symbol]
        other = Set.new #: Set[Symbol]
        nodes = [node.parameters, node.body].compact #: Array[Prism::Node]
        nodes.each do |each|
          case each
          when Prism::DefNode then next
          when Prism::LocalVariableWriteNode
            value = each.value
            LITERALS.any? { value.is_a?(_1) } ? held << each.name : other << each.name
          when Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode,
               Prism::LocalVariableAndWriteNode, Prism::RequiredParameterNode, Prism::OptionalParameterNode,
               Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode, Prism::BlockLocalVariableNode
            other << each.name
          when Prism::RestParameterNode, Prism::KeywordRestParameterNode, Prism::BlockParameterNode
            name = each.name
            other << name if name
          end
          nodes.concat(each.compact_child_nodes)
        end
        held - other
      end

      # The nodes that run code: a call, explicit or implicit (an operator
      # write, a `when` or a pattern's `===`, a rescue's match, a range's
      # `<=>`, a hash key's `eql?`, a command string), a super, a yield, a
      # block or a lambda (whose binding a callee can keep), and a
      # `defined?`. Any of them may reach an evaluator or a binding with the
      # locals of the def it runs in: a method object, a method that a
      # define_method or an alias made from one anywhere in the program, a
      # binding kept from an earlier call. Only literals and reads run none.
      RUNNERS = [
        Prism::CallNode, Prism::SuperNode, Prism::ForwardingSuperNode, Prism::YieldNode, Prism::BlockNode, Prism::LambdaNode,
        Prism::CaseNode, Prism::CaseMatchNode, Prism::MatchPredicateNode, Prism::MatchRequiredNode, Prism::RescueNode,
        Prism::RescueModifierNode, Prism::XStringNode, Prism::InterpolatedXStringNode, Prism::DefinedNode,
        Prism::PreExecutionNode, Prism::PostExecutionNode, Prism::FlipFlopNode, Prism::GlobalVariableWriteNode,
        Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::IndexOrWriteNode, Prism::IndexAndWriteNode
      ].freeze #: Array[singleton(Prism::Node)]
      # The nodes that run code again: a later statement of the loop's may
      # run before a read on the next turn.
      LOOPS = [Prism::WhileNode, Prism::UntilNode, Prism::ForNode, Prism::RetryNode, Prism::RedoNode].freeze #: Array[singleton(Prism::Node)]
      # The values a range's ends or a hash's keys can be without a call.
      PLAIN = [Prism::IntegerNode, Prism::NilNode, Prism::SymbolNode, Prism::StringNode].freeze #: Array[singleton(Prism::Node)]

      # The arguments that hand a callee no text and no object: an evaluator
      # refuses them, and a binding they return is dropped where nothing
      # reads the statement's value.
      QUIET = [Prism::SymbolNode, Prism::IntegerNode, Prism::FloatNode, Prism::NilNode, Prism::TrueNode, Prism::FalseNode].freeze #: Array[singleton(Prism::Node)]

      # What may set a local of the code under roots before a read of it.
      # body's statements order the reads.
      # @rbs roots: Array[Prism::Node]
      # @rbs body: Prism::Node?
      #: (Array[Prism::Node], Prism::Node?) -> Guard
      def guard_of(roots, body)
        top = body.is_a?(Prism::StatementsNode) ? body.body : [] #: Array[Prism::Node]
        found = [] #: Array[Prism::Node]
        quiet = Set.new #: Set[Integer]
        loops = false
        nodes = roots.dup
        nodes.each do |each|
          next if each.is_a?(Prism::DefNode)

          if each.is_a?(Prism::StatementsNode)
            # A statement whose value nothing reads, called with symbols and
            # numbers alone, gets no string to evaluate and keeps no binding.
            each.body[0...-1]&.each { |statement| quiet << statement.object_id if quiet?(statement) }
          end
          loops = true if LOOPS.any? { each.is_a?(_1) }
          found << each if runs?(each) && !quiet.include?(each.object_id)
          nodes.concat(each.compact_child_nodes)
        end
        Guard.new(exposures: found, statements: top.map { [_1.location.start_offset, _1.location.end_offset] }, loops:)
      end

      # Whether a node is a call with no block whose arguments are all
      # symbols, numbers, nil, true, or false.
      # @rbs node: Prism::Node
      #: (Prism::Node) -> bool
      def quiet?(node)
        return false unless node.is_a?(Prism::CallNode) && node.block.nil?

        (node.arguments&.arguments || []).all? { |argument| QUIET.any? { argument.is_a?(_1) } }
      end

      # Whether a node runs code.
      # @rbs node: Prism::Node
      #: (Prism::Node) -> bool
      def runs?(node)
        case node
        when Prism::RangeNode then ![node.left, node.right].compact.all? { |end_| PLAIN.any? { end_.is_a?(_1) } }
        when Prism::HashNode, Prism::KeywordHashNode
          node.elements.any? { |element| !element.is_a?(Prism::AssocNode) || PLAIN.none? { element.key.is_a?(_1) } }
        else
          RUNNERS.any? { node.is_a?(_1) } || node.class.name.to_s.end_with?("OperatorWriteNode")
        end
      end

      # Whether a read of a local comes before every node that may set it:
      # none is outside the call the walk is at, or before the read in it,
      # and no loop may run one again.
      # @rbs read: Prism::Node
      # @rbs guard: Guard
      #: (Prism::Node, Guard) -> bool
      def unexposed?(read, guard)
        return false if guard.loops

        call = @call
        statements = guard.statements
        line = statement(read, statements)
        guard.exposures.all? do |each|
          # The receiver and the arguments are read before the call runs.
          next true if call && each.equal?(call)
          # A statement of the body runs after the ones before it.
          next true if line && (later = statement(each, statements)) && later > line
          next false unless call

          inside = each.location.start_offset >= call.location.start_offset && each.location.end_offset <= call.location.end_offset
          inside && each.location.start_offset >= read.location.end_offset
        end
      end

      # Which statement of a body a node is in, by its place.
      # @rbs node: Prism::Node
      # @rbs statements: Array[[Integer, Integer]]
      #: (Prism::Node, Array[[Integer, Integer]]) -> Integer?
      def statement(node, statements)
        offset = node.location.start_offset
        statements.index { |first, last| offset >= first && offset < last }
      end

      # The literal table a receiver holds: a literal array, or a constant
      # written once to one.
      # @rbs receiver: Prism::Node?
      #: (Prism::Node?) -> Prism::ArrayNode?
      def table_of(receiver)
        case receiver
        when Prism::ArrayNode then receiver
        when Prism::ConstantReadNode then @tables[receiver.name]
        when Prism::CallNode
          receiver.name == :freeze && !receiver.arguments ? table_of(receiver.receiver) : nil
        end
      end

      # What the block's parameters can hold, for each element of the
      # table that is a literal or an array of literals. A parameter whose
      # column holds anything else holds any name.
      # @rbs block: Prism::BlockNode
      # @rbs table: Prism::ArrayNode
      #: (Prism::BlockNode, Prism::ArrayNode) -> Hash[Symbol, Array[String]]
      def bind(block, table)
        params = block.parameters
        params = params.parameters if params.is_a?(Prism::BlockParametersNode)
        return {} unless params.is_a?(Prism::ParametersNode) && params.optionals.empty? && !params.rest && params.posts.empty?

        first = params.requireds.first
        literal = ->(node) { node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode) ? node.unescaped : nil } #: ^(Prism::Node?) -> String?
        bound = {} #: Hash[Symbol, Array[String]]
        case first
        when Prism::RequiredParameterNode
          strings = table.elements.map { literal.(_1) }
          bound[first.name] = strings.compact if strings.all?
        when Prism::MultiTargetNode
          rows = table.elements
          return bound unless first.rest.nil? && first.rights.empty? && rows.all? { _1.is_a?(Prism::ArrayNode) }

          first.lefts.each_with_index do |target, index|
            next unless target.is_a?(Prism::RequiredParameterNode)

            cells = rows.map { |row| row.is_a?(Prism::ArrayNode) ? row.elements[index] : nil }
            # A short row gives nil, which names no method.
            strings = cells.compact.map { literal.(_1) }
            bound[target.name] = strings.compact if strings.all?
          end
        end
        # A parameter the block writes again holds whatever it is given.
        nodes = [block] #: Array[Prism::Node]
        nodes.each do |node|
          nodes.concat(node.compact_child_nodes)
          case node
          when Prism::LocalVariableWriteNode, Prism::LocalVariableTargetNode, Prism::LocalVariableOperatorWriteNode,
               Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode
            bound.delete(node.name)
          end
        end
        bound
      end

      # @rbs receiver: Prism::Node?
      # @rbs scope: Scope
      #: (Prism::Node?, Scope) -> Array[String]?
      def owners_of(receiver, scope)
        nesting = scope.nesting
        if receiver.nil? || receiver.is_a?(Prism::SelfNode)
          own = scope.own or return Redefined.here(nesting)
          return own == [Redefined::ANY] ? nil : own
        end
        # `self.class` in an instance method of a class is the class or a
        # subclass; anywhere else it is the class of what self may be.
        if receiver.is_a?(Prism::CallNode) && receiver.name == :class && !receiver.arguments && (receiver.receiver.nil? || receiver.receiver.is_a?(Prism::SelfNode))
          classes = Redefined.here(nesting)
          return scope.instance && classes ? @hierarchy.descendants(classes) : nil
        end

        # A local that only ever holds a literal holds no module.
        return [] if receiver.is_a?(Prism::LocalVariableReadNode) && @objects.include?(receiver.name) && unexposed?(receiver, @guard)
        # A receiver the text does not name may hold any class: a hook's
        # argument, a local, a parameter, or what a call returns.
        name = Outline.written(receiver) or return nil
        # A constant some text writes with `=` may hold any class, as
        # `Target = flag ? Box : Crate` does.
        return nil if @assigned.include?(name.split("::").last.to_s.to_sym)
        return [name.delete_prefix("::")] if name.start_with?("::")

        ([""] + nesting.reject { [Redefined::ANY, Redefined::NONE].include?(_1) || _1.include?("|") }).map { _1.empty? ? name : "#{_1}::#{name}" }
      end

      # The owners and the side a body or a string runs on. instance_eval
      # and instance_exec run on the receiver's singleton class for a def,
      # and on the receiver itself for a call of define_method, so either
      # side. A body on `X.singleton_class` runs on X's singleton class.
      # @rbs called: Symbol
      # @rbs receiver: Prism::Node?
      # @rbs scope: Scope
      #: (Symbol, Prism::Node?, Scope) -> [Array[String]?, bool?]
      def body_owners(called, receiver, scope)
        if receiver.is_a?(Prism::CallNode) && receiver.name == :singleton_class && !receiver.arguments && receiver.receiver
          owners = owners_of(receiver.receiver, scope)
          return [owners, Redefined.side(owners, true)]
        end
        [owners_of(receiver, scope), %i[instance_eval instance_exec].include?(called) ? nil : false]
      end

      # The nesting entry for a block that runs on the owners: any, none,
      # or each that a constant may name.
      # @rbs owners: Array[String]?
      #: (Array[String]?) -> String
      def entry(owners)
        return Redefined::ANY if owners.nil?

        owners.empty? ? Redefined::NONE : owners.join("|")
      end

      # @rbs node: Prism::Node
      # @rbs scope: Scope
      # @rbs owners: Array[String]?
      # @rbs singleton: bool?
      # @rbs names: Array[String | Regexp]?
      # @rbs label: String
      #: (Prism::Node, Scope, Array[String]?, bool?, Array[String | Regexp]?, String) -> void
      def add(node, scope, owners, singleton, names, label)
        return if owners&.empty?

        place = @at || node
        @found << Definition.new(path: @path, offset: place.location.start_offset, line: place.location.start_line, owners:, singleton: Redefined.side(owners, singleton),
                                 names:, label:, settled: scope.settled, def: false)
      end
    end
  end
end

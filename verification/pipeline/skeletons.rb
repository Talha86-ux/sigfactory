# frozen_string_literal: true

# Declare the app's own plain Ruby classes and modules, those no other
# contract declares, with the methods their source defines and untyped
# values. A class is declared only when its source settles every method it
# has: its body holds defs, constants, nested classes and a few known
# macros, and its superclass and mixins are other such app classes and
# modules or Ruby's own. Any other class stays undeclared.
require "prism"
require "rbs"
require "set"
require_relative "../../lib/sigfactory"
require_relative "../readers/declared_superclasses"
require_relative "../readers/controllers"

module Pipeline
  module Skeletons
    # Calls a class body may make: each defines methods Outline reads, or
    # only changes visibility, or defines none.
    MACROS = %i[attr_reader attr_writer attr_accessor private public protected module_function
                private_constant alias_method include extend].freeze
    # Ruby's own modules an app class may mix in, declared by RBS core.
    CORE_MODULES = { "Comparable" => "::Comparable", "Enumerable" => "::Enumerable[untyped]", "Kernel" => "::Kernel" }.freeze
    # Active Support's class attributes: whether each defines a reader and a
    # writer, on the class and, unless an option turns it off, on instances.
    ATTRIBUTES = { mattr_accessor: [true, true], cattr_accessor: [true, true], mattr_reader: [true, false],
                   cattr_reader: [true, false], mattr_writer: [false, true], cattr_writer: [false, true] }.freeze
    ATTRIBUTE_OPTIONS = %w[default instance_reader instance_writer instance_accessor].freeze
    DYNAMIC = %i[method_missing respond_to_missing? inherited included extended method_added].freeze
    # Library classes an app class may inherit from, which the Rails surface
    # declares, with the class macros of each that define no method on the
    # class. A block they take runs later on an instance, and defines nothing
    # unless it holds a def.
    LIBRARY_BASES = {
      "ActiveJob::Base" => %i[queue_as queue_with_priority retry_on discard_on rescue_from before_perform after_perform
        around_perform before_enqueue after_enqueue around_enqueue],
      "ActionMailer::Base" => %i[default layout rescue_from before_action after_action around_action before_deliver
        after_deliver around_deliver],
      "ActionCable::Connection::Base" => %i[identified_by rescue_from before_command after_command around_command],
      "ActionCable::Channel::Base" => %i[rescue_from before_subscribe after_subscribe before_unsubscribe after_unsubscribe
        on_subscribe on_unsubscribe periodically],
      "ActionMailbox::Base" => %i[routing rescue_from before_processing after_processing around_processing],
      "Parslet::Parser" => %i[rule root],
      # A model no other contract declares, such as one whose table the schema
      # contract leaves out, keeps its validations and callbacks.
      "ActiveRecord::Base" => %i[validates validate validates_presence_of validates_uniqueness_of validates_length_of
        validates_format_of validates_inclusion_of validates_numericality_of before_validation after_validation
        before_save after_save around_save before_create after_create around_create before_update after_update
        around_update before_destroy after_destroy around_destroy after_commit after_create_commit after_update_commit
        after_destroy_commit after_save_commit after_rollback after_initialize after_find after_touch]
    }.freeze

    # The controller bases: an app class whose superclass the signatures
    # declare, through classes they declare, down to one of these is a
    # controller.
    ROOTS = Controllers::BASES

    # Whether a class or module body holds only what Outline settles. A
    # library base's macro is settled when the class descends from that base,
    # which the caller checks: each such call adds the bases that define it
    # to needs.
    # The methods a class attribute call defines, as [singleton, name] pairs,
    # or nil when the call is not one this reads.
    def self.attribute_methods(call)
      kinds = ATTRIBUTES[call.name]
      return unless kinds && call.receiver.nil? && !call.block
      arguments = (call.arguments&.arguments || []).dup
      options = arguments.last.is_a?(Prism::KeywordHashNode) ? arguments.pop : nil
      return unless arguments.any? && arguments.all?(Prism::SymbolNode)
      off = []
      (options&.elements || []).each do |element|
        return unless element.is_a?(Prism::AssocNode) && element.key.is_a?(Prism::SymbolNode) &&
          ATTRIBUTE_OPTIONS.include?(element.key.unescaped)
        off << element.key.unescaped if element.value.is_a?(Prism::FalseNode)
      end
      reader, writer = kinds
      instance_reader = reader && !off.include?("instance_reader") && !off.include?("instance_accessor")
      instance_writer = writer && !off.include?("instance_writer") && !off.include?("instance_accessor")
      arguments.flat_map do |argument|
        name = argument.unescaped
        [([true, name] if reader), ([true, "#{name}="] if writer), ([false, name] if instance_reader),
         ([false, "#{name}="] if instance_writer)].compact
      end
    end

    def self.settled?(node, needs = [])
      library = node.is_a?(Prism::ClassNode) ? LIBRARY_BASES.values.flatten.uniq : []
      (node.body&.body || []).all? do |statement|
        case statement
        when Prism::DefNode then !DYNAMIC.include?(statement.name)
        # Outline reads the defs of `class << self` as the class's own.
        when Prism::SingletonClassNode
          statement.expression.is_a?(Prism::SelfNode) &&
            (statement.body&.body || []).none? { _1.is_a?(Prism::ClassNode) || _1.is_a?(Prism::ModuleNode) } && settled?(statement)
        when Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode, Prism::ConstantOperatorWriteNode,
             Prism::ConstantOrWriteNode, Prism::StringNode, Prism::SymbolNode then true
        when Prism::CallNode
          if statement.receiver.nil? && library.include?(statement.name)
            needs << LIBRARY_BASES.filter_map { |base, macros| base if macros.include?(statement.name) }
            !statement.block || !statement.block.breadth_first_search { _1.is_a?(Prism::DefNode) }
          elsif ATTRIBUTES.key?(statement.name)
            !attribute_methods(statement).nil?
          elsif statement.name == :delegate && statement.receiver.nil? && !statement.block
            # Outline reads Active Support's delegate of plain names to a
            # target, so the methods it defines are in the outline.
            arguments = statement.arguments&.arguments || []
            options = arguments.last
            options.is_a?(Prism::KeywordHashNode) && arguments[0...-1].all?(Prism::SymbolNode) &&
              options.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.value.is_a?(Prism::SymbolNode) } &&
              options.elements.any? { _1.key.unescaped == "to" }
          elsif statement.receiver.is_a?(Prism::SelfNode) && statement.name.end_with?("=") && !statement.block
            # An attribute write on the class, such as
            # self.enqueue_after_transaction_commit = true, calls a writer and
            # defines nothing.
            true
          elsif statement.receiver.nil? || statement.receiver.is_a?(Prism::SelfNode)
            MACROS.include?(statement.name) && !statement.block
          else
            # A call on another object, such as RATES[:x] = 1, defines no
            # method here.
            !statement.receiver.is_a?(Prism::SelfNode)
          end
        else false
        end
      end
    end

    # Each class and module the texts define, by its full name, with whether
    # every body of it is settled.
    def self.bodies(files)
      settled = Hash.new(true)
      nested = Hash.new { _1[_2] = [] }
      needs = Hash.new { _1[_2] = [] }
      attributes = Hash.new { _1[_2] = [] }
      files.each do |_, text|
        walk = lambda do |node, nesting|
          case node
          when Prism::ProgramNode then node.statements.body.each { walk.(_1, nesting) }
          when Prism::ClassNode, Prism::ModuleNode
            written = node.constant_path.slice.delete_prefix("::")
            name = node.constant_path.slice.start_with?("::") || nesting.empty? ? written : "#{nesting}::#{written}"
            settled[name] &&= settled?(node, needs[name])
            (node.body&.body || []).grep(Prism::CallNode).each { attributes[name].concat(attribute_methods(_1) || []) }
            # A constant written inside another one value, such as
            # KINDS = [OWNED = "repos"], is the class one too.
            (node.body&.body || []).grep(Prism::ConstantWriteNode).each do |write|
              write.value.breadth_first_search { nested[name] << _1.name.to_s if _1.is_a?(Prism::ConstantWriteNode); false }
            end
            (node.body&.body || []).each { walk.(_1, name) }
          when Prism::SingletonClassNode then nil
          end
        end
        result = Prism.parse(text)
        result.success? ? walk.(result.value, "") : nil
      end
      [settled, nested, needs, attributes]
    end

    def self.resolve(reference, names)
      return unless reference
      path = reference.path.delete_prefix("::")
      candidates = reference.path.start_with?("::") ? [path] : reference.nesting.map { "#{_1}::#{path}" } + [path]
      candidates.find { names.include?(_1) } || path
    end

    # A class or module Ruby itself defines, which RBS core declares.
    def self.core?(name)
      name.match?(/\A[A-Z]\w*\z/) && Object.const_defined?(name, false) && Object.const_source_location(name) == []
    end

    def self.core_exception?(name)
      return false unless name.match?(/\A[A-Z]\w*\z/) && Object.const_defined?(name, false)
      value = Object.const_get(name, false)
      value.is_a?(Class) && value <= Exception && Object.const_source_location(name) == [] && !core_generic?(name)
    end

    # RBS core declares some of them with type parameters, such as
    # KeyError[K, R], which a superclass written without arguments refuses.
    def self.core_generic?(name)
      @core_generics ||= Dir[File.join(Gem.loaded_specs.fetch("rbs").full_gem_path, "core", "**", "*.rbs")]
        .flat_map { File.read(_1, encoding: "UTF-8").scan(/^class (\w+)\[/).flatten }.to_set
      @core_generics.include?(name)
    end

    # The methods the app's source defines on classes other contracts
    # declare, such as a model's own defs or a test class's helpers, that no
    # declaration of that class, or of anything nested in its name, already
    # names. Each such def exists as written; its values stay untyped.
    DELEGATED = "(*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped"

    def self.additions(files, text, helpers)
      readable = files.select { |path, _| path.start_with?("app/", "lib/", "test/") }
      outlines = outlines_of(readable)
      decls = RBS::Parser.parse_signature(text).last
      kinds = {}
      taken = Hash.new { _1[_2] = Set.new }
      # A singleton method counts only where the owner itself declares it:
      # a nested interface, such as the relation a model answers, holds
      # instance methods of another type.
      singletons = Hash.new { _1[_2] = Set.new }
      included = Hash.new { _1[_2] = Set.new }
      walk = lambda do |decl, outer|
        next unless decl.respond_to?(:members)
        written = decl.name.to_s
        owner = written.start_with?("::") || outer.empty? ? written.delete_prefix("::") : "#{outer}::#{written}"
        # A generic class cannot be reopened without its parameters; leave it.
        generic = decl.respond_to?(:type_params) && decl.type_params.any?
        kinds[owner] = generic ? :generic : (kinds[owner] || decl.class.name.split("::").last.downcase)
        decl.members.each do |member|
          next walk.(member, owner) if member.respond_to?(:members)
          included[owner] << member.name.to_s.delete_prefix("::") if member.is_a?(RBS::AST::Members::Include)
          names = case member
                  when RBS::AST::Members::MethodDefinition, RBS::AST::Members::AttrReader then [member.name.to_s]
                  when RBS::AST::Members::AttrWriter then ["#{member.name}="]
                  when RBS::AST::Members::AttrAccessor then [member.name.to_s, "#{member.name}="]
                  when RBS::AST::Members::Alias then [member.new_name.to_s]
                  else []
                  end
          # A name declared on the owner or anything nested in it, such as
          # its record interface, counts for the owner: its type is closer
          # than an untyped skeleton.
          singletons[owner].merge(names) if member.is_a?(RBS::AST::Members::MethodDefinition) && member.kind != :instance
          next if member.is_a?(RBS::AST::Members::MethodDefinition) && member.kind == :singleton
          # A relation answers a class method untyped; that says nothing of the
          # instance method of the same name.
          next if decl.is_a?(RBS::AST::Declarations::Interface) && member.is_a?(RBS::AST::Members::MethodDefinition) &&
            member.overloads.map { _1.method_type.to_s } == [DELEGATED]
          parts = owner.split("::")
          parts.each_index { taken[parts[0.._1].join("::")].merge(names) }
        end
      end
      decls.each { walk.(_1, "") }
      controllers = Controllers.of(readable).map { _1.fetch(:owner) }.to_set
      known = ->(name) { outlines.key?(name) || kinds.key?(name) }
      renamed = helper_overrides(readable)
      rows = []
      rbs = +""
      outlines.sort.each do |name, parts|
        next unless kinds[name] == parts.first.kind && parts.map(&:kind).uniq.one?
        methods = parts.flat_map(&:defined_methods).reverse.uniq { [_1.singleton, _1.name] }.reverse
        methods = methods.reject { (_1.singleton ? singletons[name] : taken[name]).include?(_1.name) }
        # A controller may already have a declaration from another contract.
        # Its subclasses inherit the helper only if the include is on that
        # controller. A nearer constant can hide even a declared helper.
        mixins = parts.flat_map(&:includes).filter_map do |ref|
          if controllers.include?(name)
            helper = Sigfactory::Signatures.resolve(ref, known)
            if helpers.include?(helper)
              next unless kinds[helper] == "module" && outlines.fetch(helper).all? { _1.kind == "module" }
              next helper unless included[name].include?(helper)
            end
          end
          path = ref.path.delete_prefix("::")
          nested = ref.nesting.each_index.map { |index| "#{ref.nesting[0..index].join("::")}::#{path}" }
          path if kinds[path] == "module" && !outlines.key?(path) && nested.none? { kinds.key?(_1) } && !included[name].include?(path)
        end
        # The helper an ActionView::TestCase includes by its name.
        helper = tested_helper(name, parts, kinds, renamed)
        mixins << helper if helper && !included[name].include?(helper)
        mixins.uniq!
        next if methods.empty? && mixins.empty?
        rbs << "#{kinds[name]} ::#{name}\n"
        mixins.each { rbs << "  include ::#{_1}\n" }
        methods.each do |method|
          rbs << "  #{line(method)}\n"
          rows << { owner: name, name: method.name, singleton: method.singleton, parameters: method.parameters.map(&:kind) }
        end
        rbs << "end\n"
      end
      # A def outside any class or module is a private method of Object. One
      # Ruby itself already answers keeps its core type.
      top = readable.flat_map { |_, source| top_level_defs(source).map(&:slice) }
      unless top.empty?
        methods = Sigfactory::Outline.of("class Object\n  private\n#{top.join("\n")}\nend\n").flat_map(&:defined_methods)
          .reverse.uniq(&:name).reverse
          .reject { taken["Object"].include?(_1.name) || Object.method_defined?(_1.name) || Object.private_method_defined?(_1.name) }
        unless methods.empty?
          rbs << "class ::Object\n"
          methods.each do |method|
            rbs << "  #{line(method)}\n"
            rows << { owner: "Object", name: method.name, singleton: false, parameters: method.parameters.map(&:kind) }
          end
          rbs << "end\n"
        end
      end
      [rbs, rows]
    end

    def self.implicit_namespaces(paths)
      paths.filter_map do |path|
        parts = path.split("/")
        next unless parts.first == "app" && parts.size > 3 && !%w[assets javascript views].include?(parts[1])
        parts = parts.drop(2)
        parts = parts.drop(1) if parts.first == "concerns"
        parts[0..-2]
      end.flat_map { |dirs| (1..dirs.size).map { dirs.first(_1) } }.uniq
        .map { |dirs| dirs.map { |dir| dir.split("_").map(&:capitalize).join }.join("::") }
    end

    # The outlines of the files by name. Outline reads a def at the top of a
    # file as a private method of Object, as Ruby makes it; here those defs
    # have one writer, at the end of additions, which keeps the core type of
    # a method Ruby itself answers. So Object keeps only what a reopened
    # `class Object` defines.
    def self.outlines_of(files)
      top = files.flat_map { |_, source| top_level_defs(source).map { _1.name.to_s } }.to_set
      files.flat_map { |_, source| Sigfactory::Outline.of(source) }.filter_map do |outline|
        next outline unless outline.name == "Object" && !top.empty?
        kept = outline.defined_methods.reject { !_1.singleton && top.include?(_1.name) }
        next if kept.empty? && outline.constants.empty? && outline.private_constants.empty? && outline.includes.empty? &&
          outline.extends.empty? && outline.superclass.nil?
        outline.with(defined_methods: kept)
      end.group_by(&:name)
    end

    def self.top_level_defs(source)
      result = Prism.parse(source)
      return [] unless result.success?
      result.value.statements.body.grep(Prism::DefNode).reject(&:receiver)
    end

    # ActionView::TestCase includes the helper module its name gives,
    # dropping Test and then each last name segment until a module answers
    # (ActiveSupport::Testing::ConstantLookup). A class that names its helper
    # with tests, or sets helper_class, is left alone; helper only adds.
    def self.tested_helper(name, parts, kinds, renamed)
      return if renamed.include?(name)
      return unless parts.any? { _1.superclass&.path&.delete_prefix("::") == "ActionView::TestCase" }
      names = name.split("::")
      until names.empty?
        names[-1] = names[-1].sub(/Test\z/, "")
        candidate = names.join("::")
        return candidate if kinds[candidate] == "module"
        # A class is passed over, as Ruby does; a name the signature does not
        # declare may still be a module, so the search stops there.
        return unless kinds[candidate] == "class"
        names.pop
      end
    end

    def self.helper_overrides(files)
      found = Set.new
      files.each do |_, text|
        result = Prism.parse(text)
        next unless result.success?
        walk = lambda do |node, nesting|
          next unless node
          if node.is_a?(Prism::ClassNode)
            name = [nesting, node.constant_path.slice.delete_prefix("::")].reject(&:empty?).join("::")
            calls = node.body ? node.body.breadth_first_search { _1.is_a?(Prism::CallNode) && %i[tests helper_class=].include?(_1.name) } : nil
            found << name if calls
            node.body&.compact_child_nodes&.each { walk.(_1, name) }
          elsif node.is_a?(Prism::ModuleNode)
            name = [nesting, node.constant_path.slice.delete_prefix("::")].reject(&:empty?).join("::")
            node.body&.compact_child_nodes&.each { walk.(_1, name) }
          else
            node.compact_child_nodes.each { walk.(_1, nesting) }
          end
        end
        walk.(result.value, "")
      end
      found
    end

    def self.line(method)
      initialize = method.name == "initialize" && !method.singleton
      visibility = method.visibility == "private" && !initialize ? "private " : ""
      "#{visibility}def #{'self.' if method.singleton}#{Sigfactory::Signatures.method_name(method.name)}: " \
        "#{Sigfactory::Signatures.parameters(method.parameters)} #{Sigfactory::Signatures::BLOCK} -> #{initialize ? 'void' : 'untyped'}"
    end

    # Whether a class's superclasses, through the app's own, reach base.
    def self.descends?(name, base, shapes)
      seen = []
      while (shape = shapes[name]) && !seen.include?(name)
        seen << name
        name = shape[:superclass]
        return true if name == base
      end
      false
    end

    def self.mailer?(name, kept) = descends?(name, "ActionMailer::Base", kept)

    # gem_classes are the gem classes the gem constant contract declares
    # later, which an app class may inherit.
    def self.render(files, text, gem_classes = [])
      own = files.select { |path, _| path.start_with?("app/", "lib/") }
      outlines = outlines_of(own)
      settled, nested, needs, attributes = bodies(own)
      declared = text.scan(/^\s*(?:class|module) ::([\w:]+)/).flatten.to_set
      # Every class the signatures so far declare, nested ones included, as
      # the signatures declare it: a contract may declare a library class
      # with its superclass, and an app class may inherit it.
      declared_superclasses = DeclaredSuperclasses.of(text)
      declared_classes = declared_superclasses.keys.to_set
      names = outlines.keys.to_set
      # Library modules an earlier contract declares, such as a Rails helper
      # the Rails surface lists with every method untyped.
      library = text.scan(/^module ::([\w:]+)$/).flatten.to_set - names
      shapes = {}
      # A helper may also run in a controller that explicitly includes it.
      # Its location alone never grants a controller its methods.
      helpers = own.select { |path, _| path.start_with?("app/helpers/") }
        .flat_map { |_, source| Sigfactory::Outline.of(source) }.select { _1.kind == "module" }.map(&:name).to_set
      outlines.each do |name, parts|
        kinds = parts.map(&:kind).uniq
        supers = parts.filter_map { resolve(_1.superclass, names) }.uniq
        next shapes[name] = { reason: "declared by another contract", superclass: (supers.first if supers.one?) } if declared.include?(name)
        next shapes[name] = { reason: "both class and module" } unless kinds.one?
        next shapes[name] = { reason: "a body Outline does not settle" } unless settled[name]
        next shapes[name] = { reason: "more than one superclass" } if supers.size > 1
        # A module method runs on whatever includes the module, which its
        # source does not name.
        # One that extends itself runs them on the module, which it names.
        itself = parts.any? { |part| part.extends.any? { resolve(_1, names) == name } }
        if kinds.first == "module" && !helpers.include?(name) && !itself && parts.flat_map(&:defined_methods).any? { !_1.singleton }
          next shapes[name] = { reason: "instance methods of a module" }
        end
        mixins = parts.flat_map { |part| part.includes.map { [:include, resolve(_1, names)] } + part.extends.map { [:extend, resolve(_1, names)] } }.uniq
        methods = parts.flat_map(&:defined_methods).reverse.uniq { [_1.singleton, _1.name] }.reverse
        shapes[name] = { kind: kinds.first, superclass: supers.first, mixins:, methods:, constants: (parts.flat_map(&:constants) + nested[name]).uniq }
      end
      # A directory under an autoload root with no file of its own is a module
      # the autoloader makes (Zeitwerk's implicit namespace), such as Users for
      # app/controllers/users/. It counts only where Ruby does not define the
      # name already and the source names a constant inside it, which also
      # settles the spelling.
      implicit_namespaces(own.map(&:first)).each do |name|
        next if shapes.key?(name) || declared.include?(name) || core?(name.split("::").first)
        next unless outlines.keys.any? { _1.start_with?("#{name}::") }
        shapes[name] = { kind: "module", superclass: nil, mixins: [], methods: [], constants: [] }
      end
      # A class stays declared only while everything it leans on is.
      kept = ->(name) { shapes[name] && !shapes[name][:reason] && shapes[name][:kind] }
      loop do
        dropped = shapes.select do |name, shape|
          next false if shape[:reason]
          parent = name.rpartition("::").first
          reasons = []
          reasons << "its namespace is not declared" unless parent.empty? || declared.include?(parent) || kept.(parent) || core?(parent)
          superclass = shape[:superclass]
          # A superclass that the signatures so far declare as a class is one
          # a model or a controller may inherit: ApplicationRecord, or a
          # library's controller that a contract declares with its own
          # superclass. Any other class there, such as a value type of Active
          # Model, a later contract declares with its own members.
          inherited = declared_classes.include?(superclass) &&
            (descends?(name, "ActiveRecord::Base", shapes) || DeclaredSuperclasses.reaches?(superclass, ROOTS, declared_superclasses))
          reasons << "superclass #{superclass}" if superclass && kept.(superclass) != "class" && !core_exception?(superclass) &&
            !LIBRARY_BASES.key?(superclass) && !gem_classes.include?(superclass) && !inherited
          needs.fetch(name, []).each do |bases|
            reasons << "macro of #{bases.join(' or ')}" unless bases.any? { descends?(name, _1, shapes) }
          end
          shape[:mixins].each do |_, mixin|
            reasons << "mixin #{mixin}" unless kept.(mixin) == "module" || CORE_MODULES.key?(mixin) || library.include?(mixin)
          end
          shape[:reason] = reasons.first if reasons.any?
          reasons.any?
        end
        break if dropped.empty?
      end
      kept = shapes.reject { _2[:reason] }
      rbs = +""
      rows = []
      # The library bases the kept classes inherit, declared empty where no
      # contract declares them; the Rails surface adds their methods.
      kept.values.filter_map { _1[:superclass] }.uniq.select { LIBRARY_BASES.key?(_1) && !declared.include?(_1) }.sort.each do |base|
        parts = base.split("::")
        (1...parts.size).map { parts.first(_1).join("::") }.each { rbs << "module ::#{_1}\nend\n" unless declared.include?(_1) }
        rbs << "class ::#{base}\nend\n"
      end
      # Active Support defines the class attribute macros on Module
      # (core_ext/module/attribute_accessors.rb).
      macros = kept.keys.any? { attributes[_1].any? } ? own.values.flat_map { _1.scan(/^\s*((?:m|c)attr_(?:accessor|reader|writer))\b/).flatten }.uniq.sort : []
      macros -= text.scan(/^\s*def ((?:m|c)attr_\w+):/).flatten
      rbs << "class ::Module\n#{macros.map { "  def #{_1}: (*untyped) ?{ () -> untyped } -> untyped\n" }.join}end\n" unless macros.empty?
      kept.keys.sort_by { [_1.count(":"), _1] }.each do |name|
        shape = kept.fetch(name)
        head = shape[:kind] == "class" && shape[:superclass] ? "class ::#{name} < ::#{shape[:superclass]}" : "#{shape[:kind]} ::#{name}"
        rbs << "#{head}\n"
        shape[:mixins].each { |kind, mixin| rbs << "  #{kind} #{CORE_MODULES.fetch(mixin, "::#{mixin}")}\n" }
        shape[:constants].each { rbs << "  #{_1}: untyped\n" }
        shape[:methods].each do |method|
          initialize = method.name == "initialize" && !method.singleton
          visibility = method.visibility == "private" && !initialize ? "private " : ""
          parameters = Sigfactory::Signatures.parameters(method.parameters)
          rbs << "  #{visibility}def #{'self.' if method.singleton}#{Sigfactory::Signatures.method_name(method.name)}: " \
                 "#{parameters} #{Sigfactory::Signatures::BLOCK} -> #{initialize ? 'void' : 'untyped'}\n"
          rows << { owner: name, name: method.name, singleton: method.singleton, parameters: method.parameters.map(&:kind) }
        end
        # Parslet's rule(:name) { ... } defines the instance method name, whose
        # body runs the block on the parser (Parslet::ClassMethods#rule), so the
        # block's self is the parser and each rule is an untyped method.
        if descends?(name, "Parslet::Parser", kept)
          rules = own.values.flat_map do |source|
            Prism.parse(source).value.breadth_first_search_all { _1.is_a?(Prism::ClassNode) && _1.constant_path.slice.delete_prefix("::") == name }
              .flat_map { |node| (node.body&.body || []).grep(Prism::CallNode) }
              .select { _1.name == :rule && _1.receiver.nil? && _1.arguments&.arguments&.first.is_a?(Prism::SymbolNode) }
              .map { _1.arguments.arguments.first.unescaped }
          end.uniq
          rules.reject { |rule| shape[:methods].any? { !_1.singleton && _1.name == rule } }.sort.each do |rule|
            rbs << "  def #{Sigfactory::Signatures.method_name(rule)}: () -> untyped\n"
          end
          rbs << "  def self.rule: (::Symbol) { () [self: ::#{name}] -> untyped } -> untyped\n"
        end
        attributes[name].uniq.each do |singleton, method|
          next if shape[:methods].any? { _1.singleton == singleton && _1.name == method }
          type = method.end_with?("=") ? "(untyped) -> untyped" : "() -> untyped"
          rbs << "  def #{'self.' if singleton}#{method}: #{type}\n"
        end
        # A mailer answers each public action on the class too, which builds
        # the message and returns a delivery (ActionMailer::Base.method_missing).
        if mailer?(name, kept)
          singletons = shape[:methods].select(&:singleton).map(&:name)
          shape[:methods].each do |method|
            next if method.singleton || method.visibility != "public" || method.name == "initialize" || singletons.include?(method.name)
            rbs << "  def self.#{Sigfactory::Signatures.method_name(method.name)}: " \
                   "#{Sigfactory::Signatures.parameters(method.parameters)} #{Sigfactory::Signatures::BLOCK} -> untyped\n"
          end
        end
        rbs << "end\n"
      end
      left =shapes.select { _2[:reason] }.transform_values { _1[:reason] }
      added, more = additions(files, text + rbs, helpers)
      [text + rbs + added, { declared: kept.size, added: more.size, methods: rows + more, left:,
        assumptions: ["The app's files under app/ and lib/ are what defines these classes and modules",
                      "No other file reopens them, and no code outside them defines methods on them"] }]
    end
  end
end

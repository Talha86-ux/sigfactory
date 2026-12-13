# frozen_string_literal: true

# Declare the app's own plain Ruby classes and modules, those no other
# contract declares, with the methods their source defines and untyped
# values. A class is declared only when its source settles every method it
# has: its body holds defs, constants, nested classes and a few known
# macros, and its superclass and mixins are other such app classes and
# modules or Ruby's own. Any other class stays undeclared.
require "prism"
require_relative "../../lib/railscan"

module PortableSkeletons
  # Calls a class body may make: each defines methods Outline reads, or
  # only changes visibility, or defines none.
  MACROS = %i[attr_reader attr_writer attr_accessor private public protected module_function
              private_constant alias_method include extend].freeze
  # Ruby's own modules an app class may mix in, declared by RBS core.
  CORE_MODULES = { "Comparable" => "::Comparable", "Enumerable" => "::Enumerable[untyped]", "Kernel" => "::Kernel" }.freeze
  DYNAMIC = %i[method_missing respond_to_missing? inherited included extended method_added].freeze

  # Whether a class or module body holds only what Outline settles.
  def self.settled?(node)
    (node.body&.body || []).all? do |statement|
      case statement
      when Prism::DefNode then !DYNAMIC.include?(statement.name)
      when Prism::ClassNode, Prism::ModuleNode, Prism::ConstantWriteNode, Prism::ConstantOperatorWriteNode,
           Prism::ConstantOrWriteNode, Prism::StringNode, Prism::SymbolNode then true
      when Prism::CallNode
        if statement.receiver.nil? || statement.receiver.is_a?(Prism::SelfNode)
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
    files.each do |_, text|
      walk = lambda do |node, nesting|
        case node
        when Prism::ProgramNode then node.statements.body.each { walk.(_1, nesting) }
        when Prism::ClassNode, Prism::ModuleNode
          written = node.constant_path.slice.delete_prefix("::")
          name = node.constant_path.slice.start_with?("::") || nesting.empty? ? written : "#{nesting}::#{written}"
          settled[name] &&= settled?(node)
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
    [settled, nested]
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
    value.is_a?(Class) && value <= Exception && Object.const_source_location(name) == []
  end

  def self.render(files, text)
    own = files.select { |path, _| path.start_with?("app/", "lib/") }
    outlines = own.flat_map { |_, source| Railscan::Outline.of(source) }.group_by(&:name)
    settled, nested = bodies(own)
    declared = text.scan(/^\s*(?:class|module) ::([\w:]+)/).flatten.to_set
    names = outlines.keys.to_set
    shapes = {}
    outlines.each do |name, parts|
      kinds = parts.map(&:kind).uniq
      supers = parts.filter_map { resolve(_1.superclass, names) }.uniq
      next shapes[name] = { reason: "declared by another contract" } if declared.include?(name)
      next shapes[name] = { reason: "both class and module" } unless kinds.one?
      next shapes[name] = { reason: "a body Outline does not settle" } unless settled[name]
      next shapes[name] = { reason: "more than one superclass" } if supers.size > 1
      # A module method runs on whatever includes the module, which its
      # source does not name.
      if kinds.first == "module" && parts.flat_map(&:defined_methods).any? { !_1.singleton }
        next shapes[name] = { reason: "instance methods of a module" }
      end
      mixins = parts.flat_map { |part| part.includes.map { [:include, resolve(_1, names)] } + part.extends.map { [:extend, resolve(_1, names)] } }.uniq
      methods = parts.flat_map(&:defined_methods).reverse.uniq { [_1.singleton, _1.name] }.reverse
      shapes[name] = { kind: kinds.first, superclass: supers.first, mixins:, methods:, constants: (parts.flat_map(&:constants) + nested[name]).uniq }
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
        reasons << "superclass #{superclass}" if superclass && kept.(superclass) != "class" && !core_exception?(superclass)
        shape[:mixins].each do |_, mixin|
          reasons << "mixin #{mixin}" unless kept.(mixin) == "module" || CORE_MODULES.key?(mixin)
        end
        shape[:reason] = reasons.first if reasons.any?
        reasons.any?
      end
      break if dropped.empty?
    end
    kept = shapes.reject { _2[:reason] }
    rbs = +""
    rows = []
    kept.keys.sort_by { [_1.count(":"), _1] }.each do |name|
      shape = kept.fetch(name)
      head = shape[:kind] == "class" && shape[:superclass] ? "class ::#{name} < ::#{shape[:superclass]}" : "#{shape[:kind]} ::#{name}"
      rbs << "#{head}\n"
      shape[:mixins].each { |kind, mixin| rbs << "  #{kind} #{CORE_MODULES.fetch(mixin, "::#{mixin}")}\n" }
      shape[:constants].each { rbs << "  #{_1}: untyped\n" }
      shape[:methods].each do |method|
        initialize = method.name == "initialize" && !method.singleton
        visibility = method.visibility == "private" && !initialize ? "private " : ""
        parameters = Railscan::Signatures.parameters(method.parameters)
        rbs << "  #{visibility}def #{'self.' if method.singleton}#{Railscan::Signatures.method_name(method.name)}: " \
               "#{parameters} #{Railscan::Signatures::BLOCK} -> #{initialize ? 'void' : 'untyped'}\n"
        rows << { owner: name, name: method.name, singleton: method.singleton, parameters: method.parameters.map(&:kind) }
      end
      rbs << "end\n"
    end
    left = shapes.select { _2[:reason] }.transform_values { _1[:reason] }
    [text + rbs, { declared: kept.size, methods: rows, left:,
      assumptions: ["The app's files under app/ and lib/ are what defines these classes and modules",
                    "No other file reopens them, and no code outside them defines methods on them"] }]
  end
end

# frozen_string_literal: true

# Type literal uses of Rails' built-in validators on known string columns.
module PortableValidations
  # The model query plan looks up its markers.
  OBSERVED_BY = %w[model_query_conformance].freeze
  MARKERS = {
    "activemodel" => {
      "lib/active_model/validations/validates.rb" => ["def validates(*attributes)",
        # Rails 8.2 merges conditions instead of replacing them; the contract
        # takes no condition option.
        ["validates_with(validator, defaults.merge(_parse_validates_options(options)))",
          "validates_with(validator, _merge_validates_options(defaults, _parse_validates_options(options)))"]],
      "lib/active_model/validations/length.rb" => ["def validate_each(record, attribute, value)"],
      "lib/active_model/validations/format.rb" => ["regexp = resolve_value(record, options[:with])"],
      "lib/active_model/validations/presence.rb" => ["record.errors.add(attr_name, :blank, **options) if value.blank?"]
    },
    # Rails 8.2 picks the existing id where there is a primary key; a record
    # is still invalid exactly when one exists.
    "activerecord" => { "lib/active_record/validations/uniqueness.rb" => [["if relation.exists?",
      "existing = primary_key.present? ? relation.pick(primary_key) : relation.exists?"]] }
  }.freeze
  OBSERVATIONS = %w[valid presence length format uniqueness].freeze

  def self.option(node, regexps)
    return unless node.is_a?(Prism::AssocNode)
    key = PortableSchema.literal(node.key)
    value = node.value
    return key if %w[presence uniqueness].include?(key) && value.is_a?(Prism::TrueNode)
    return unless value.is_a?(Prism::HashNode) && value.elements.one?
    entry = value.elements.first
    return unless entry.is_a?(Prism::AssocNode)
    selector = PortableSchema.literal(entry.key)
    argument = entry.value
    case [key, selector]
    when ["length", "maximum"]
      key if argument.is_a?(Prism::IntegerNode) && argument.value >= 0
    when ["format", "with"]
      key if argument.is_a?(Prism::RegularExpressionNode) ||
        (argument.is_a?(Prism::ConstantReadNode) && regexps.include?(argument.name.to_s))
    end
  end

  # The files that define the modules a class includes by name.
  def self.included_paths(files, name, klass)
    included = included_names(name, klass)
    files.filter_map do |path, text|
      next unless path.end_with?(".rb")
      found = false
      walk = lambda do |node, nesting|
        case node
        when Prism::ModuleNode, Prism::ClassNode
          inner = [*nesting, node.constant_path.slice]
          found ||= node.is_a?(Prism::ModuleNode) && included.include?(inner.join("::"))
          node.body&.compact_child_nodes&.each { walk.(_1, inner) }
        else
          node.compact_child_nodes.each { walk.(_1, nesting) }
        end
      end
      walk.(Prism.parse(text).value, [])
      path if found
    end
  end

  # Each name an `include` in the class body may mean, from the class's
  # own name outward, as Ruby looks a constant up in the class body.
  def self.included_names(name, klass)
    outer = name.split("::")
    (klass.body&.body || []).grep(Prism::CallNode).select { _1.name == :include && !_1.receiver }
      .flat_map { (_1.arguments&.arguments || []).select { |arg| arg.is_a?(Prism::ConstantReadNode) || arg.is_a?(Prism::ConstantPathNode) } }
      .flat_map { |arg| outer.size.downto(0).map { [*outer.first(_1), arg.slice.delete_prefix("::")].join("::") } }
  end

  # The validates calls in the `included do` blocks of the modules a class
  # includes by name: Active Support runs those on the class, so they are
  # the class's calls too.
  def self.included_calls(files, name, klass)
    included = included_names(name, klass)
    calls = []
    files.each do |path, text|
      next unless path.end_with?(".rb")
      walk = lambda do |node, nesting|
        case node
        when Prism::ModuleNode, Prism::ClassNode
          inner = [*nesting, node.constant_path.slice]
          if node.is_a?(Prism::ModuleNode) && included.include?(inner.join("::"))
            (node.body&.body || []).grep(Prism::CallNode).select { _1.name == :included && !_1.receiver && _1.block.is_a?(Prism::BlockNode) }
              .each { |hook| calls.concat((hook.block.body&.body || []).grep(Prism::CallNode).select { _1.name == :validates && !_1.receiver }) }
          end
          node.body&.compact_child_nodes&.each { walk.(_1, inner) }
        else
          node.compact_child_nodes.each { walk.(_1, nesting) }
        end
      end
      walk.(Prism.parse(text).value, [])
    end
    calls
  end

  def self.scan(klass, fields, regexps, extra = [])
    calls = (klass.body&.body || []).grep(Prism::CallNode).select { _1.name == :validates && !_1.receiver } + extra
    rows = calls.filter_map do |call|
      args = call.arguments&.arguments
      next unless args&.size == 2 && !call.block && args.first.is_a?(Prism::SymbolNode) && args.last.is_a?(Prism::KeywordHashNode)
      field = PortableSchema.literal(args.first)
      next unless fields.include?(field)
      options = args.last.elements.map { option(_1, regexps) }
      next unless options.any? && options.none?(&:nil?) && options.uniq == options
      { field:, options:, line: call.location.start_line }
    end
    rows.size == calls.size ? rows : []
  end

  def self.method_type(row)
    options = row.fetch("options").map do |option|
      case option
      when "presence", "uniqueness" then "#{option}: true"
      when "length" then "length: { maximum: ::Integer }"
      when "format" then "format: { with: ::Regexp }"
      else raise "Unsupported validator #{option}"
      end
    end
    "(:#{row.fetch('field')}, #{options.join(', ')}) -> void"
  end

  def self.members(rows)
    return "" if rows.empty?
    types = rows.map { method_type(_1.transform_keys(&:to_s)) }.uniq
    "  def self.validates: #{types.join("\n    | ")}\n"
  end

  def self.probe(signature, report)
    model = report.fetch(:models, []).find { _1.fetch(:validations, []).any? }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    row = model.fetch(:validations).first
    samples = { "presence" => "true", "uniqueness" => "true", "length" => "{ maximum: 4 }", "format" => "{ with: /a/ }" }
    args = row.fetch(:options).map { "#{_1}: #{samples.fetch(_1)}" }.join(", ")
    ruby = <<~RUBY
      class SigfactoryValidationProbe
        def valid = #{owner}.validates(:#{row.fetch(:field)}, #{args})
        def unknown = #{owner}.validates(:sigfactory_unknown_field, #{args})
      end
    RUBY
    rbs = "class ::SigfactoryValidationProbe\n  def valid: () -> void\n  def unknown: () -> void\nend\n"
    errors = Portable.measure({ "app/validation_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    valid_failure = errors.one? && errors.first.fetch(:line) == 3 &&
      %w[Ruby::ArgumentTypeMismatch Ruby::UnresolvedOverloading].include?(errors.first.fetch(:id))
    raise "Unexpected built-in validation diagnostics #{errors}" unless valid_failure
    { accepted: 1, rejected: 1 }
  end
end

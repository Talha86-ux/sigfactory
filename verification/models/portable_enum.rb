# frozen_string_literal: true

require_relative "portable_schema"

module PortableEnum
  # The model query plan looks up its markers.
  OBSERVED_BY = %w[model_query_conformance].freeze
  MARKERS = [
    "def enum(name, values = nil, **options)", "enum_values[label] = value",
    "mapping.key(subtype.deserialize(value))", "subtype.serialize(mapping.fetch(value, value))",
    "pairs = values.respond_to?(:each_pair) ? values.each_pair : values.each_with_index",
    "unless value.blank? || mapping.has_key?(value) || mapping.has_value?(value)"
  ].freeze
  INTEGER_MARKERS = ["def serialize(value)", "int = value.to_i", "return if non_numeric_string?(value)"].freeze
  CODE = /\A[a-zA-Z0-9_-]+\z/
  CONFIGURATIONS = %i[attribute enum serialize store normalizes encrypts attr_reader attr_accessor alias_attribute].freeze

  def self.storage_kind(kind)
    case kind
    when :string, :text then :string
    when :integer, :bigint then :integer
    end
  end

  def self.hash_pairs(node, storage)
    return unless node.elements.any?
    node.elements.map do |pair|
      return unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
      label = pair.key.unescaped
      return unless PortableSchema::IDENT.match?(label)
      value = pair.value
      if storage == :integer && value.is_a?(Prism::IntegerNode)
        [label, value.value]
      elsif storage == :string && value.is_a?(Prism::StringNode) && CODE.match?(value.unescaped)
        [label, value.unescaped]
      else
        return
      end
    end
  end

  def self.array_pairs(node, storage)
    return unless storage == :integer && node.elements.any?
    return unless node.elements.all?(Prism::SymbolNode) || node.elements.all?(Prism::StringNode)
    labels = node.elements.map(&:unescaped)
    return unless labels.all? { PortableSchema::IDENT.match?(_1) }
    labels.each_with_index.to_a
  end

  def self.mapping(node, storage)
    pairs = case node
            when Prism::HashNode then hash_pairs(node, storage)
            when Prism::ArrayNode then array_pairs(node, storage)
            end
    pairs.to_h if pairs && pairs.map(&:first).uniq.size == pairs.size
  end

  def self.definition_type(node, pairs)
    if node.is_a?(Prism::HashNode)
      "{ #{pairs.map { |label, code| "#{label}: #{code.inspect}" }.join(', ')} }"
    else
      symbols = node.elements.first.is_a?(Prism::SymbolNode)
      "[#{pairs.keys.map { |label| symbols ? label.to_sym.inspect : label.dump }.join(', ')}]"
    end
  end

  def self.default_option(node, pairs)
    return [nil] unless node
    return unless node.is_a?(Prism::KeywordHashNode) && node.elements.one?
    option = node.elements.first
    return unless option.is_a?(Prism::AssocNode) && option.key.slice == "default:"
    value = option.value
    case value
    when Prism::SymbolNode
      [value.unescaped.to_sym.inspect] if pairs.key?(value.unescaped)
    when Prism::StringNode
      [value.unescaped.dump] if pairs.key?(value.unescaped) || pairs.value?(value.unescaped)
    when Prism::IntegerNode
      [value.value.to_s] if pairs.value?(value.value)
    end
  end

  def self.contract(call, statements, model)
    return unless call.name == :enum && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args && (2..3).cover?(args.size) && args.first.is_a?(Prism::SymbolNode)
    name = args.first.unescaped
    column = model.fetch(:columns).find { _1[:name] == name }
    storage = storage_kind(column&.fetch(:kind))
    return unless storage
    return if statements.any? do |other|
      next false if other.equal?(call)
      (other.is_a?(Prism::DefNode) && %W[#{name} #{name}=].include?(other.name.to_s)) ||
        (other.is_a?(Prism::CallNode) && CONFIGURATIONS.include?(other.name) &&
          (other.arguments&.arguments || []).any? { PortableSchema.literal(_1) == name })
    end
    pairs = mapping(args[1], storage) or return
    option = default_option(args[2], pairs) or return
    labels = pairs.keys.map(&:dump)
    input = (labels + pairs.keys.map { _1.to_sym.inspect } + pairs.values.map(&:inspect)).uniq
    query = storage == :integer ? "::String | ::Symbol | ::Integer | nil" : "::String | ::Symbol | nil"
    { name:, line: call.location.start_line, mapping: pairs, storage:, definition: definition_type(args[1], pairs),
      read: "(#{labels.join(' | ')})?", write: (input + ["nil"]).join(" | "), query:, default: option.first }
  end

  def self.contracts(klass, model)
    statements = klass.body&.body || []
    return [] if statements.grep(Prism::DefNode).any? { _1.receiver && _1.name == :enum }
    statements.grep(Prism::CallNode).filter_map { contract(_1, statements, model) }
  end

  def self.members(contract)
    name = contract.fetch(:name)
    options = contract[:default] ? ", default: #{contract[:default]}" : ""
    [
      "  def #{name}: () -> #{contract.fetch(:read)}",
      "  def #{name}=: (#{contract.fetch(:write)}) -> void",
      "  def self.enum: (:#{name}, #{contract.fetch(:definition)}#{options}) -> void"
    ]
  end
end

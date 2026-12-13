# frozen_string_literal: true

require_relative "../models/portable_schema"

# Infer the return type of a bounded string builder from ordinary Ruby core dispatch.
module PortableStringBuilders
  OBSERVATIONS = %w[letters sample joined empty_sample empty_join].freeze

  def self.unparen(node)
    while node.is_a?(Prism::ParenthesesNode) && node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
      node = node.body.body.first
    end
    node
  end

  def self.range_count(node, kind)
    range = unparen(node)
    return unless range.is_a?(Prism::RangeNode) && !range.exclude_end?
    lower, upper = range.left, range.right
    if kind == :alphabet
      return unless [lower, upper].all? { _1.is_a?(Prism::StringNode) && _1.unescaped.match?(/\A[a-z]\z/) }
      first, last = lower.unescaped.ord, upper.unescaped.ord
    else
      return unless [lower, upper].all? { _1.is_a?(Prism::IntegerNode) && _1.value.positive? }
      first, last = lower.value, upper.value
    end
    [last - first + 1, 0].max
  end

  def self.expression(node, locals)
    node = unparen(node)
    case node
    when Prism::StringNode then { type: :string, tree: ["literal"] }
    when Prism::LocalVariableReadNode then locals[node.name]
    when Prism::CallNode then operation(node, locals)
    end
  end

  def self.operation(node, locals)
    return unless node.receiver && !node.safe_navigation?
    args = node.arguments&.arguments || []
    if node.name == :map && args.empty? && node.block.is_a?(Prism::BlockNode) && !node.block.parameters
      count = range_count(node.receiver, :integer)
      statements = node.block.body
      return unless count && statements.is_a?(Prism::StatementsNode) && statements.body.one?
      value = expression(statements.body.first, locals)
      return { type: :array, count:, tree: ["mapped", count, value.fetch(:tree)] } if value && value.fetch(:type) == :string
    end
    return if node.block
    if node.name == :to_a && args.empty?
      count = range_count(node.receiver, :alphabet)
      return { type: :array, count:, tree: ["alphabet", count] } if count
    end
    input = expression(node.receiver, locals)
    return unless input && input.fetch(:type) == :array
    if node.name == :sample && args.empty? && input.fetch(:count).positive?
      { type: :string, tree: ["sample", input.fetch(:tree)] }
    elsif node.name == :join && (args.empty? || (args.one? && args.first.is_a?(Prism::StringNode)))
      { type: :string, tree: ["join", input.fetch(:tree)] }
    end
  end

  def self.scan(klass)
    methods = (klass.body&.body || []).grep(Prism::DefNode).select(&:receiver).group_by(&:name)
    methods.values.filter_map do |rows|
      next unless rows.one?
      method = rows.first
      next unless method.receiver.is_a?(Prism::SelfNode) && !method.parameters && PortableSchema::IDENT.match?(method.name.to_s)
      next unless method.body.is_a?(Prism::StatementsNode)
      *prefix, tail = method.body.body
      locals = {}
      valid = prefix.all? do |assignment|
        next false unless assignment.is_a?(Prism::LocalVariableWriteNode) && !locals.key?(assignment.name)
        locals[assignment.name] = expression(assignment.value, locals)
      end
      next unless valid
      value = expression(tail, locals)
      tree = value&.fetch(:tree)
      next unless value&.fetch(:type) == :string && tree.first == "join"
      { name: method.name.to_s, line: method.location.start_line, tree: }
    end
  end

  def self.probe(signature, report)
    model = report.fetch(:models, []).find { _1.fetch(:string_builders, []).any? }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    name = model.fetch(:string_builders).first.fetch(:name)
    ruby = "class SigfactoryStringBuilderProbe\n  def valid = #{owner}.#{name}\n  def invalid = #{owner}.#{name}\nend\n"
    rbs = "class ::SigfactoryStringBuilderProbe\n  def valid: () -> ::String\n  def invalid: () -> ::Integer\nend\n"
    errors = Portable.measure({ "app/string_builder_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    raise "Unexpected string builder diagnostics #{errors}" unless errors.map { _1.values_at(:line, :id) } == [[3, "Ruby::MethodBodyTypeMismatch"]]
    { accepted: 1, rejected: 1 }
  end
end

# frozen_string_literal: true

require_relative "receiver_conformance"
require "rbs"
require "rbs/test"

module LiteralConformance
  def self.verify(key, entry, scopes)
    method, node = ProjectionConformance.resolve(key, entry, scopes)
    names = entry.fetch("formals", [])
    defaults = entry.fetch("optional_defaults", {})
    parameters = names.map { [defaults.key?(_1) ? :opt : :req, _1.to_sym] }
    keywords = entry.fetch("keywords", {}).transform_keys(&:to_sym)
    actual_keywords = node.parameters&.keywords || []
    required, optional = actual_keywords.partition { _1.is_a?(Prism::RequiredKeywordParameterNode) }
    required_keys = required.map(&:name)
    optional_keys = optional.map(&:name)
    observed_keys = required_keys.map { [:keyreq, _1] } + optional_keys.map { [:key, _1] }
    raise "Unexpected keyword sites" unless observed_keys == keywords.map { |name, data| [data.fetch("kind").to_sym, name] }
    raise "Unexpected literal method parameters" unless method.parameters == parameters + observed_keys
    actual_defaults = node.parameters&.optionals || []
    raise "Unexpected default sites" unless actual_defaults.map { _1.name.to_s } == defaults.keys
    (actual_defaults + optional).each do |param|
      literal_types = [Prism::StringNode, Prism::IntegerNode, Prism::FloatNode, Prism::SymbolNode,
                       Prism::NilNode, Prism::TrueNode, Prism::FalseNode]
      raise "Nonliteral default" unless literal_types.include?(param.value.class)
    end
    min = names.size - defaults.size
    flow = nil
    if entry["flow"]
      flow = LocalReturns.infer(node, names)
      raise "Changed local bindings" unless flow && JSON.parse(JSON.generate(flow)) == entry.fetch("flow")
      raise "Unexpected literal origin" unless flow.fetch(:result).fetch(:type) == entry.fetch("type")
    else
      expected = expected_literal(node, entry)
    end
    row = { key:, arity: names.size, min_arity: min, type: entry.fetch("type"), empty_body: !!entry["empty_body"],
            required_keys:, optional_keys: }
    row.merge!(formals: names, flow:) if flow
    receivers = ReceiverConformance.receivers(key, scopes, method.owner)
    return row.merge(cases: 0) if receivers.empty?

    receiver = receivers.first
    signatures = RBS::Parser.parse_signature("type result = #{entry.fetch('type')}").last
    type = signatures.fetch(0).type
    check = RBS::Test::TypeCheck.new(self_class: Object, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                   sample_size: 1, unchecked_classes: [])
    inputs = [nil, false, 42, +"text", Object.new]
    cases = 0
    key_sets = [required_keys, required_keys + optional_keys]
    optional_keys.each { key_sets << required_keys + [_1] }
    (min..names.size).each do |arity|
      key_sets.uniq.each do |keys|
        samples = arity.zero? && keys.empty? ? [nil] : inputs
        samples.each do |value|
          args = Array.new(arity, value)
          observed = method.bind_call(receiver, *args, **keys.to_h { [_1, value] })
          if !check.value(observed, type) || (!flow && (observed.class != expected.class || observed != expected))
            raise "Wrong literal return #{key}"
          end
          cases += 1
        end
      end
    end
    required_args = required_keys.to_h { [_1, nil] }
    [min - 1, names.size + 1].select { _1 >= 0 }.each do |arity|
      reject_call(method, receiver, Array.new(arity), required_args, key)
    end
    required_keys.each do |name|
      reject_call(method, receiver, Array.new(min), required_args.reject { |k, _| k == name }, key)
    end
    unless keywords.empty?
      unknown = :__sigfactory_unknown
      unknown = "#{unknown}_".to_sym while keywords.key?(unknown)
      reject_call(method, receiver, Array.new(min), required_args.merge(unknown => nil), key)
    end
    row.merge(cases:)
  end

  def self.expected_literal(node, entry)
    if entry["empty_body"]
      raise "Unexpected nonempty body" if node.body
    else
      raise "Unexpected literal method body" unless node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
    end
    expr = node.body&.body&.first
    if expr.is_a?(Prism::ReturnNode)
      args = expr.arguments&.arguments || []
      raise "Unexpected return values" if args.size > 1
      expr = args.first
    end
    case expr
    when Prism::StringNode then expr.unescaped
    when Prism::SymbolNode then expr.unescaped.to_sym
    when Prism::IntegerNode, Prism::FloatNode then expr.value
    when Prism::TrueNode then true
    when Prism::FalseNode then false
    when Prism::NilNode, nil then nil
    else raise "Unexpected literal expression"
    end
  end

  def self.reject_call(method, receiver, positional, keywords, key)
    method.bind_call(receiver, *positional, **keywords)
    raise "Unexpected call accepted #{key}"
  rescue ArgumentError
    # Ruby rejects the call before entering the literal body.
  end
end

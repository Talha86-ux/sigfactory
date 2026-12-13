# frozen_string_literal: true

require_relative "../values/portable_constants"

# A factory may return a freshly created record even when it writes an association.
module PortableRecordFactories
  OBSERVATIONS = %w[record_kept association_created failure_raises].freeze

  def self.create_keys(call)
    return unless call.is_a?(Prism::CallNode) && call.name == :create! && call.receiver && !call.block && !call.safe_navigation?
    arguments = call.arguments&.arguments || []
    return [] if arguments.empty?
    return unless arguments.one? && arguments.first.is_a?(Prism::KeywordHashNode)
    keys = arguments.first.elements.map do |arg|
      next unless arg.is_a?(Prism::AssocNode)
      value = arg.value
      literal = PortableConstants.scalar(value)
      plain_call = value.is_a?(Prism::CallNode) && !value.receiver && !value.arguments && !value.block && !value.safe_navigation?
      PortableSchema.literal(arg.key) if literal || plain_call
    end
    keys if keys.none?(&:nil?) && keys.uniq == keys
  end

  def self.local?(node, binding)
    node.is_a?(Prism::LocalVariableReadNode) && node.name == binding && node.depth.zero?
  end

  def self.factory(definition, owner, fields, associations)
    return unless definition.receiver.is_a?(Prism::SelfNode) && !definition.parameters && PortableSchema::IDENT.match?(definition.name.to_s)
    return unless definition.body.is_a?(Prism::StatementsNode) && (2..3).cover?(definition.body.body.size)
    assignment, *effects, tail = definition.body.body
    return unless assignment.is_a?(Prism::LocalVariableWriteNode) && local?(tail, assignment.name)
    create = assignment.value
    keys = create_keys(create)
    return unless keys && create.receiver.slice.delete_prefix("::") == owner && (keys - fields).empty?
    children = effects.filter_map do |effect|
      child_keys = create_keys(effect)
      next unless child_keys
      receiver = effect.receiver
      next unless receiver.is_a?(Prism::CallNode) && !receiver.arguments && !receiver.block && !receiver.safe_navigation? &&
        local?(receiver.receiver, assignment.name)
      child_fields = associations[receiver.name.to_s]
      next unless child_fields && (child_keys - child_fields).empty?
      { association: receiver.name.to_s, keys: child_keys, line: effect.location.start_line }
    end
    return unless children.size == effects.size
    { name: definition.name.to_s, line: definition.location.start_line, keys:, children:, binding: assignment.name.to_s }
  end

  def self.scan(klass, owner, fields, associations)
    body = klass.body&.body || []
    owner_targets = body.grep(Prism::ClassNode) + body.grep(Prism::ModuleNode)
    return [] if owner_targets.any? { _1.constant_path.slice == owner } || body.grep(Prism::ConstantWriteNode).any? { _1.name.to_s == owner }
    definitions = body.grep(Prism::DefNode).select(&:receiver).group_by(&:name)
    return [] if definitions.key?(:create!) || definitions.key?(:new)
    definitions.values.filter_map do |rows|
      factory(rows.first, owner, fields, associations) if rows.one?
    end
  end

  def self.probe(signature, report)
    model = report.fetch(:models, []).find { _1.fetch(:factories, []).any? }
    return { accepted: 0, rejected: 0 } unless model
    owner = "::#{model.fetch(:name)}"
    name = model.fetch(:factories).first.fetch(:name)
    source = "class SigfactoryRecordFactoryProbe\n  def valid = #{owner}.#{name}\n  def invalid = #{owner}.#{name}\nend\n"
    types = "class ::SigfactoryRecordFactoryProbe\n  def valid: () -> #{owner}\n  def invalid: () -> ::Integer\nend\n"
    errors = Portable.measure({ "app/record_factory_probe.rb" => source }, signature + types).fetch(:diagnostics)
    raise "Unexpected record factory diagnostics #{errors}" unless errors.map { _1.values_at(:line, :id) } == [[3, "Ruby::MethodBodyTypeMismatch"]]
    { accepted: 1, rejected: 1 }
  end
end

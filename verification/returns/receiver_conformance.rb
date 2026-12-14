# frozen_string_literal: true

require_relative "projection_conformance"

module ReceiverConformance
  def self.receivers(key, scopes, scope)
    return [ProjectionConformance.receiver(key, scopes, scope)] if key[3]

    Array.new(2) { ProjectionConformance.receiver(key, scopes, scope) }
  rescue TypeError
    case Module.instance_method(:name).bind_call(scope)
    when "FalseClass" then [false]
    when "TrueClass" then [true]
    when "NilClass" then [nil]
    else ObjectSpace.each_object(scope).take(2)
    end
  end

  def self.verify(key, evidence, scopes)
    method, node = ProjectionConformance.resolve(key, evidence, scopes)
    slots = node.parameters&.requireds || []
    raise "Unexpected parameters" unless method.parameters == slots.map { [:req, _1.name] } &&
      slots.map { _1.name.to_s } == evidence.fetch("formals", [])
    raise "Unexpected body" unless node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
    expression = node.body.body.first
    if expression.is_a?(Prism::ReturnNode)
      args = expression.arguments&.arguments
      raise "Unexpected return" unless args&.one?
      expression = args.first
    end
    raise "Unexpected receiver expression" unless expression.is_a?(Prism::SelfNode)

    receivers = receivers(key, scopes, method.owner)
    return { key:, arity: slots.size, cases: 0 } if receivers.empty?

    receivers.each do |receiver|
      observed = method.bind_call(receiver, *Array.new(slots.size, nil))
      raise "Lost receiver identity #{key}" unless BasicObject.instance_method(:equal?).bind_call(observed, receiver)
    end
    { key:, arity: slots.size, cases: receivers.size }
  end
end

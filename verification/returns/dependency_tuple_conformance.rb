# frozen_string_literal: true

require "json"
require "rbs"
require "rbs/test"
require_relative "projection_conformance"
require_relative "tuple_returns"
require_relative "record_returns"

module DependencyTupleConformance
  def self.verify(key, evidence, scopes)
    method, node = ProjectionConformance.resolve(key, evidence, scopes)
    names = evidence.fetch("formals", [])
    raise "Unexpected tuple parameters" unless method.parameters == names.map { [:req, _1.to_sym] }
    raise "Unexpected tuple body" unless node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
    record = evidence.key?("record")
    shape = record ? RecordReturns.infer(node.body.body.first, names) : TupleReturns.infer(node.body.body.first, names)
    raise "Changed collection evidence" unless shape && JSON.parse(JSON.generate(shape)) == evidence.fetch(record ? "record" : "tuple")
    items = record ? shape.values : shape

    receiver = begin
      ProjectionConformance.receiver(key, scopes, method.owner)
    rescue TypeError
      return { key:, arity: names.size, cases: 0, reason: "no fresh receiver" }
    end
    checker = RBS::Test::TypeCheck.new(self_class: Object, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                      sample_size: 1, unchecked_classes: [])
    types = items.filter_map { _1[:type] }.uniq.to_h do |label|
      [label, RBS::Parser.parse_signature("type result = #{label}").last.first.type]
    end
    samples = [Array.new(names.size) { Object.new }]
    per_slot = [nil, false, 42, +"word"]
    names.each_index do |slot|
      per_slot.each do |value|
        args = samples.first.dup
        args[slot] = value
        samples << args
      end
    end
    previous = nil
    samples.each do |args|
      actual = method.bind_call(receiver, *args)
      raise "Reused return value #{key}" if actual.equal?(previous)
      actual_values = if record
                        keys = shape.keys.map(&:to_sym)
                        raise "Wrong record keys #{key}" unless actual.instance_of?(Hash) && actual.keys.sort == keys
                        keys.map { actual.fetch(_1) }
                      else
                        raise "Wrong tuple shape #{key}" unless actual.instance_of?(Array) && actual.size == items.size
                        actual
                      end
      items.zip(actual_values).each do |item, value|
        if item.key?(:slot)
          raise "Wrong tuple projection #{key}" unless BasicObject.instance_method(:equal?).bind_call(value, args[item.fetch(:slot)])
        else
          raise "Wrong tuple literal #{key}" unless checker.value(value, types.fetch(item.fetch(:type)))
        end
      end
      previous = actual
    end
    row = { key:, arity: names.size, cases: samples.size }
    record ? row.merge(fields: shape) : row.merge(items:)
  end
end

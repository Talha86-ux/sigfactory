# frozen_string_literal: true

require_relative "projection_conformance"
require_relative "indexed_returns"

module IndexedConformance
  def self.verify(key, entry, scopes)
    method, node = ProjectionConformance.resolve(key, entry, scopes)
    names = entry.fetch("formals")
    raise "Unexpected lookup parameters" unless method.parameters == names.map { [:req, _1.to_sym] }
    fact = IndexedReturns.infer(node, names)
    raise "Changed lookup evidence" unless fact && JSON.parse(JSON.generate(fact)) == entry.fetch("indexed")
    row = { key:, arity: names.size, formals: names, indexed: fact }
    tuple = fact.key?(:indices)
    indices = tuple ? fact.fetch(:indices) : [fact.fetch(:index)]
    return row.merge(cases: 0, reason: "lookup too distant for a hit") if indices.any? { _1.abs > 64 }
    return row.merge(cases: 0, reason: "nonstandard Array lookup") if Array.instance_method(:[]).source_location

    receiver = begin
      ProjectionConformance.receiver(key, scopes, method.owner)
    rescue TypeError
      return row.merge(cases: 0, reason: "no fresh receiver")
    end
    slot = fact.fetch(:slot)
    needed = indices.map { _1.negative? ? _1.abs : _1 + 1 }
    sizes = [0, *needed.flat_map { [_1 - 1, _1, _1 + 1] }].uniq.sort
    arrays = sizes.map { |size| Array.new(size) { Object.new } }
    arrays.concat([Array.new(needed.max, nil), Array.new(needed.max, false)])
    arrays.each do |array|
      expected = indices.map do |index|
        position = index.negative? ? array.size + index : index
        position.between?(0, array.size - 1) ? array.fetch(position) : nil
      end
      args = Array.new(names.size)
      args[slot] = array
      actual = method.bind_call(receiver, *args)
      values = if tuple
                 raise "Wrong indexed tuple length #{key}" unless actual.instance_of?(Array) && actual.size == expected.size
                 actual
               else
                 [actual]
               end
      unless values.zip(expected).all? { |value, wanted| BasicObject.instance_method(:equal?).bind_call(value, wanted) }
        raise "Wrong indexed result #{key}"
      end
    end
    row.merge(cases: arrays.size)
  end
end

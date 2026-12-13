# frozen_string_literal: true

# Compare Lean's smallest counterexample with the actual diagnostic and Ruby dispatch.
require_relative "../../lib/sigfactory/false_signatures"

def receiver(required, optional, rest, trailing)
  names = Array.new(required) { |i| "a#{i}" }
  names.concat(Array.new(optional) { |i| "b#{i} = nil" })
  names << "*args" if rest == 1
  names.concat(Array.new(trailing) { |i| "c#{i}" })
  Class.new { class_eval("def call(#{names.join(', ')}) = true", __FILE__, __LINE__) }.new
end

def accepts?(object, count)
  object.call(*Array.new(count))
rescue ArgumentError
  false
end

objects = Hash.new { |hash, key| hash[key] = receiver(*key) }
pairs = 0
refused = 0
STDIN.each_line do |line|
  fields = line.split
  expected = fields.pop
  source, target = fields.map { Integer(_1) }.each_slice(4).to_a
  required, optional, rest, trailing = source
  shape = Sigfactory::FalseSignatures::Shape.new(
    required:, optional:, rest: rest == 1, trailing:, required_keywords: [],
    optional_keywords: [], keyword_rest: false, text: "()", at: Sigfactory::FalseSignatures::Place.new(path: "test.rbs", line: 1, column: 0)
  )
  parameters = objects[target].method(:call).parameters.map do |kind, name|
    Sigfactory::Facts::Parameter.new(kind: kind.to_s, name: name&.to_s)
  end
  compatible = Sigfactory::FalseSignatures.refusals(shape, parameters).empty?
  # Beyond both finite bounds, only rest parameters can accept further arguments.
  limit = [source, target].map { |r, o, _, t| r + o + t }.max + 1
  actual = (0..limit).find { |n| accepts?(objects[source], n) && !accepts?(objects[target], n) }
  raise "Disagreement on #{line}Ruby found #{actual.inspect}" unless compatible == (expected == "-") && (actual || "-").to_s == expected

  pairs += 1
  refused += 1 if actual
end
abort "Incomplete corpus" unless pairs == 48**2 && objects.size == 48
puts "#{pairs} pairs, #{refused} counterexamples, no disagreements"

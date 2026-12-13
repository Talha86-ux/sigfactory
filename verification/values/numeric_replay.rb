# frozen_string_literal: true

class AmountParser
  def convert(input)
    return 0.25 if input == "quarter"

    input.match?(/\A[0-9]+(?:\.[0-9]+)?\z/) ? input.to_f : nil
  end
end

inputs = { "word" => "quarter", "int" => "12", "decimal" => "12.5", "long" => "9" * 400,
           "newline" => "1\n", "empty" => "", "negative" => "-12", "trailing" => "12xyz", "exponent" => "1e2" }
parser = AmountParser.new
seen = []
STDIN.each_line do |line|
  name, expected = line.split
  seen << name
  result = parser.convert(inputs.fetch(name))
  actual = case result
           when nil then "nil"
           when Float then result.finite? ? "finite" : "infinite"
           else raise "Unexpected result type: #{result.class}"
           end
  raise "#{name}: #{actual} != #{expected}" unless actual == expected
end
raise unless seen.sort == inputs.keys.sort
nonempty = inputs.values.map { parser.convert(_1) }.compact
raise unless nonempty.size == 4 && nonempty.any?(&:infinite?)
[nonempty, [0.0], [-2.5, 1.0], [Float::INFINITY, -Float::INFINITY]].each do |sample|
  raise unless [sample.min, sample.max, sample.sum / sample.size].all? { _1.is_a?(Float) }
end
raise unless [].min.nil? && [].max.nil? && [].sum.is_a?(Integer)
begin
  nonempty.max.round
  raise "Rounding infinity unexpectedly succeeded"
rescue FloatDomainError
  puts "#{seen.size} numeric cases matched CRuby. Compaction kept infinity and rounding raised."
end

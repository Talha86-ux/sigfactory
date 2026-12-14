# frozen_string_literal: true

# Runs each case that NumericParsers.lean prints through a parser of the
# shape the contract types, on CRuby's own String and Float, and stops
# when one differs from the model. It also holds what the notes of the
# numeric contract lean on: compact keeps an infinite Float, the extrema
# and the mean of a nonempty list of Floats are Floats, and rounding
# infinity raises. It loads no gem and no application: the rule is about
# Ruby's own methods alone.

require_relative "../../conformance"

Contracts::Conformance.run("numeric_parsers", application: false) do |check|
  # A parser of the shape the contract reads: a literal alias, then a
  # pattern that selects to_f or nil.
  convert = lambda do |input|
    return 0.25 if input == "quarter"

    input.match?(/\A[0-9]+(?:\.[0-9]+)?\z/) ? input.to_f : nil
  end

  inputs = { "word" => "quarter", "int" => "12", "decimal" => "12.5", "long" => "9" * 400,
             "newline" => "1\n", "empty" => "", "negative" => "-12", "trailing" => "12xyz", "exponent" => "1e2" }
  check.cases(inputs) do |_name, input|
    case (result = check.observing { convert.call(input) })
    when nil then "nil"
    when Float then result.finite? ? "finite" : "infinite"
    else raise "Unexpected result type: #{result.class}"
    end
  end

  nonempty = inputs.values.map { convert.call(_1) }.compact
  check.holds("compact keeps the four Floats, an infinite one too") { nonempty.size == 4 && nonempty.any?(&:infinite?) }
  check.holds("min, max, and the mean of a nonempty list of Floats are Floats") do
    [nonempty, [0.0], [-2.5, 1.0], [Float::INFINITY, -Float::INFINITY]].all? do |sample|
      [sample.min, sample.max, sample.sum / sample.size].all? { _1.is_a?(Float) }
    end
  end
  check.holds("an empty list has no extrema and an Integer sum") { [].min.nil? && [].max.nil? && [].sum.is_a?(Integer) }
  check.holds("rounding infinity raises") do
    nonempty.max.round
    false
  rescue FloatDomainError
    true
  end
end

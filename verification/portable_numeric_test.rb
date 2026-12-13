# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_numeric"

class PortableNumericTest < Minitest::Test
  PARSER = <<~'SOURCE'
    def parse(token)
      return 0.25 if token == "quarter"
      token.match?(/\A\d+\z/) ? token.to_f : nil
    end
  SOURCE

  def test_parser_branches
    node = PortableSchema.parse(PARSER).first
    assert_equal ["::Float", "::Float", "nil"], PortableNumeric.parser(node).map { _1[:result] }
    replacements = { "token.to_f" => "other.to_f", ": nil" => ": 0", "0.25" => "value",
                     "token.match?" => "token.scan" }
    replacements.each do |before, after|
      assert_nil PortableNumeric.parser(PortableSchema.parse(PARSER.sub(before, after)).first)
    end
  end

  def sites(prefix, guard: "values.size > 1")
    node = PortableSchema.parse(<<~SOURCE).first
      def totals(tokens)
        values = tokens.map { |token| parse(token) }.compact
        if #{guard}
          #{prefix}
          low = values.min
          high = values.max
          mean = values.sum / values.size
        end
      end
    SOURCE
    PortableNumeric.annotation_sites(node, PortableNumeric.map_sites(node).fetch(0)).map(&:last)
  end

  def test_aggregate_requires_a_nonempty_stable_collection
    assert_equal %w[compact min max mean], sites("")
    assert_equal ["compact"], sites("values.clear")
    assert_equal ["compact"], sites("", guard: "values.size > -1")
    assert_equal ["compact"], sites("values = []")
  end
end

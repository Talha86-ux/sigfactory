# frozen_string_literal: true

# What the contract writes on a made-up parcel model whose helper maps its
# tokens through a private parser: the parser's signature and its exits,
# no parser for a method of another shape, and nothing for a helper whose
# input is not a list of Strings.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "numeric_parsers"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../application/portable"

class NumericParsersTest < Minitest::Test
  include Contracts::ContractCase

  PATH = "app/models/parcel.rb"
  PARCEL = <<~'SOURCE'
    class Parcel
      def totals(tokens)
        values = tokens.map { |token| parse(token) }.compact
        if values.size > 1
          low = values.min
          high = values.max
          mean = values.sum / values.size
        end
      end

      private

      def parse(token)
        return 0.25 if token == "quarter"
        token.match?(/\A\d+\z/) ? token.to_f : nil
      end
    end
  SOURCE
  BEFORE = "class ::Parcel\nend\n"
  OBJECTS = [{ owner: "Parcel", path: PATH, helper: "totals", input: "::Array[::String]" }].freeze

  def parsed(source = PARCEL, objects: OBJECTS)
    written("numeric_parsers", text: BEFORE, files: { PATH => source }, report: { contracts: { objects: { rows: objects } } })
  end

  # The bytes and the report that the stage gave before it moved into
  # this folder.
  def test_a_parser_takes_a_string_and_gives_a_float_or_nil
    text, report = parsed
    assert_equal "#{BEFORE}class ::Parcel\n  private\n  def parse: (::String) -> ::Float?\nend\n", text
    assert_equal [{ owner: "Parcel", path: PATH, method: :parse, line: 13,
                    uses: [{ parser: :parse, line: 3, column: 4, collection: :values }],
                    exits: [{ line: 14, result: "::Float" }, { line: 15, result: "::Float" }, { line: 15, result: "nil" }],
                    input: "::String", type: "::Float?" }], report.fetch(:parsers)
    assert_equal ["ordinary String comparison, match? and to_f", "the constructor input hypothesis applies to the private helper"],
                 report.fetch(:assumptions)
    assert_equal 1, Contracts::NumericParsers.probe(text, report)
  end

  def test_a_method_of_another_shape_is_no_parser
    replacements = { "token.to_f" => "other.to_f", ": nil" => ": 0", "0.25" => "value", "token.match?" => "token.scan" }
    replacements.each do |before, after|
      assert_equal [BEFORE, { parsers: [] }], parsed(PARCEL.sub(before, after)), "#{before} -> #{after}"
    end
  end

  def test_a_helper_of_other_input_has_no_parser
    assert_equal [BEFORE, { parsers: [] }], parsed(objects: [OBJECTS.first.merge(input: "::Array[::Integer]")])
    assert_equal [BEFORE, { parsers: [] }], parsed(objects: [])
  end
end

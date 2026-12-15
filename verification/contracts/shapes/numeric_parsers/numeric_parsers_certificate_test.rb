# frozen_string_literal: true

# Holds the certificate of the parser contract to what it is for: it
# states the model's theorem for each parser that the written RBS types
# as `(::String) -> ::Float?` with exits that give a Float and nil, and
# stops for a signature or exits of another shape. Each case runs
# `certify` and Lean on a made-up output folder, so it needs `lean` and
# no application.

require "minitest/autorun"
require_relative "../../contract_case"

class NumericParsersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ROW = { owner: "Parcel", method: "parse", input: "::String", type: "::Float?",
          exits: [{ result: "::Float" }, { result: "nil" }] }.freeze
  SIGNATURE = "class ::Parcel\n  private\n  def parse: (::String) -> ::Float?\nend\n"

  def accepted(row = ROW, signatures: SIGNATURE) = certified("numeric_parsers", report: { parsers: [row] }, signatures:)

  def test_the_written_parser_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_parser_written_to_give_a_float_alone_is_not_certified
    assert_raises(RuntimeError) { accepted(signatures: SIGNATURE.sub("::Float?", "::Float")) }
  end

  def test_a_parser_that_the_rbs_lost_is_not_certified
    assert_raises(RuntimeError) { accepted(signatures: "class ::Parcel\nend\n") }
  end

  def test_a_parser_with_no_exit_that_gives_nil_is_not_certified
    assert_raises(RuntimeError) { accepted(ROW.merge(exits: [{ result: "::Float" }])) }
  end


  # As many parsers as MANY on one model.
  def test_many_parsers_are_accepted
    names = (1..MANY).map { "parse_#{_1}" }
    signatures = "class ::Parcel\n  private\n#{names.map { "  def #{_1}: (::String) -> ::Float?\n" }.join}end\n"
    assert_equal [true, ""], certified("numeric_parsers", report: { parsers: names.map { ROW.merge(method: _1) } }, signatures:)
  end
end

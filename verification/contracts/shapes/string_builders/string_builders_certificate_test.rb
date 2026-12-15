# frozen_string_literal: true

# Holds the certificate of the string builder contract to what it is for:
# Lean accepts signatures that declare each valid builder as
# `() -> ::String`, and refuses a wrong return type, a builder with
# parameters, a builder left out, and a tree that samples an empty array.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require_relative "../../contract_case"

class StringBuildersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::Parcel
      def self.new_code: () -> ::String
    end
  RBS

  TREE = ["join", ["mapped", 3, ["join", ["mapped", 3, ["sample", ["alphabet", 26]]]]]].freeze

  def accepted(signatures, builders = [{ name: "new_code", tree: TREE }]) =
    certified("string_builders", report: { models: [{ name: "Parcel", string_builders: builders }] }, signatures:)

  def test_declared_string_builders_are_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_a_builder_with_another_return_type_or_parameters_is_refused
    ["() -> ::Integer", "(::Integer) -> ::String"].each do |changed|
      passed, printed = accepted(SIGNATURES.sub("() -> ::String", changed))
      refute passed, changed
      assert_match(/declared .*is false/m, printed)
    end
  end

  def test_a_builder_left_out_or_with_an_empty_sample_is_refused
    refute accepted("class ::Parcel\nend\n").first
    refute accepted(SIGNATURES, [{ name: "new_code", tree: ["sample", ["alphabet", 0]] }]).first
  end

  NAMES = (1..MANY).map { "new_code_#{_1}" }.freeze
  def builders(names = NAMES) = "class ::Parcel\n#{names.map { "  def self.#{_1}: () -> ::String\n" }.join}end\n"
  def many = NAMES.map { { name: _1, tree: TREE } }

  def test_many_builders_are_accepted
    assert_equal [true, ""], accepted(builders, many)
  end

  # A builder that the application writes with a long type is refused by
  # Lean, not by the text that holds it.
  def test_a_wrong_builder_among_many_is_refused
    refute accepted(builders.sub("new_code_60: () -> ::String", "new_code_60: () -> #{LONG_TYPE}"), many).first
    refute accepted(builders(NAMES.drop(1)), many).first
  end
end

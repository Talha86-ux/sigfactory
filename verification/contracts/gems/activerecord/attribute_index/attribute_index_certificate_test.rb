# frozen_string_literal: true

# Holds the certificate of the attribute index contract to what it is
# for: Lean accepts `[]` declarations that end with the untyped fallback
# and type every expected column, and refuses a wrong column type, a
# missing column, or a missing fallback. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"

class AttributeIndexCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::Parcel
      def []: (:label) -> (::String?)
            | (:phase) -> (("ready" | "packed")?)
            | (:marks_count) -> (::Integer?)
            | (::Symbol | ::String) -> untyped
    end
  RBS

  COLUMNS = [["label", "::String?"], ["phase", '("ready" | "packed")?'], ["marks_count", "::Integer?"]].freeze

  def accepted(signatures, columns = COLUMNS) =
    certified("attribute_index", report: { models: [{ name: "Parcel", columns: }] }, signatures:)

  def test_valid_attribute_index_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a missing column" => [SIGNATURES.sub(/\n +\| \(:marks_count\) -> \(::Integer\?\)/, "")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  # The old test held these changes to the statement of the indexed
  # columns, so their refusal names that statement.
  def test_wrong_column_type_or_fallback_is_refused_by_the_statement_of_the_index
    assert_certificate(
      refused: /indexedKey\b.*is false/m,
      "a wrong column type" => [SIGNATURES.sub("(:label) -> (::String?)", "(:label) -> (::Integer?)")],
      "a wrong fallback" => [SIGNATURES.sub("(::Symbol | ::String) -> untyped", "(::Symbol) -> untyped")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  # As many columns as an application can hold, and one with a long type.
  WIDE = ((1..MANY).map { ["field_#{_1}", "::Integer?"] } + [["phase", LONG_TYPE]]).freeze

  def wide_signatures(columns = WIDE)
    overloads = columns.map { |field, type| "(:#{field}) -> (#{type})" } + ["(::Symbol | ::String) -> untyped"]
    "class ::Parcel\n  def []: #{overloads.join("\n        | ")}\nend\n"
  end

  def test_a_model_with_many_columns_is_accepted_and_a_wrong_or_missing_column_among_them_is_refused
    assert_certificate(
      "a wrong column among many" => [wide_signatures.sub("(:field_60) -> (::Integer?)", "(:field_60) -> (::String?)")],
      "a missing column among many" => [wide_signatures(WIDE.drop(1))]
    ) { |signatures = wide_signatures| accepted(signatures, WIDE) }
  end

  # Lean decides the indexed statement of a wide model in the kernel, and
  # with a long type changed the kernel refuses the proof of the false
  # statement as an application type mismatch of decide over indexed, not
  # with "is false".
  def test_a_wrong_member_of_a_long_type_among_many_is_refused
    assert_certificate(
      refused: /\(kernel\) application type mismatch.*decide\s+\(indexed/m,
      "a wrong member of the long type among many" => [wide_signatures.sub('"state_12"', '"state_13"')]
    ) { |signatures = wide_signatures| accepted(signatures, WIDE) }
  end
end

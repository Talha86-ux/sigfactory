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

  def test_valid_attribute_index_is_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_wrong_column_type_or_fallback_is_refused
    [["(:label) -> (::String?)", "(:label) -> (::Integer?)"],
      ["(::Symbol | ::String) -> untyped", "(::Symbol) -> untyped"]].each do |written, changed|
      passed, printed = accepted(SIGNATURES.sub(written, changed))
      refute passed, changed
      assert_match(/indexed .*is false/m, printed)
    end
  end

  def test_a_missing_column_is_refused
    refute accepted(SIGNATURES.sub(/\n +\| \(:marks_count\) -> \(::Integer\?\)/, "")).first
  end

  # As many columns as an application can hold, and one with a long type.
  WIDE = ((1..MANY).map { ["field_#{_1}", "::Integer?"] } + [["phase", LONG_TYPE]]).freeze

  def wide_signatures(columns = WIDE)
    overloads = columns.map { |field, type| "(:#{field}) -> (#{type})" } + ["(::Symbol | ::String) -> untyped"]
    "class ::Parcel\n  def []: #{overloads.join("\n        | ")}\nend\n"
  end

  def test_a_model_with_many_columns_is_accepted
    assert_equal [true, ""], accepted(wide_signatures, WIDE)
  end

  def test_a_wrong_or_missing_column_among_many_is_refused
    refute accepted(wide_signatures.sub("(:field_60) -> (::Integer?)", "(:field_60) -> (::String?)"), WIDE).first
    refute accepted(wide_signatures.sub('"state_12"', '"state_13"'), WIDE).first
    refute accepted(wide_signatures(WIDE.drop(1)), WIDE).first
  end
end

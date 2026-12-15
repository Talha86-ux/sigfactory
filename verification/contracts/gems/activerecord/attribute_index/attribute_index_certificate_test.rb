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
end

# frozen_string_literal: true

# Holds the certificate of the column predicate contract to what it is
# for: Lean accepts signatures that declare each query predicate as
# `() -> bool` and each dirty predicate as
# `(?from: untyped, ?to: untyped) -> bool`, and refuses a wrong return
# type or a missing predicate. Each case runs `certify` and Lean on a
# made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class ColumnPredicatesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::Parcel
      def label?: () -> bool
      def label_changed?: (?from: untyped, ?to: untyped) -> bool
    end
  RBS

  def accepted(signatures) =
    certified("column_predicates",
      report: { models: [{ name: "Parcel", predicates: %w[label?], dirty: %w[label_changed?] }] },
      signatures:)

  def test_valid_predicates_are_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_wrong_return_type_or_options_is_refused
    [["def label?: () -> bool", "def label?: () -> ::String"],
      ["def label_changed?: (?from: untyped, ?to: untyped) -> bool", "def label_changed?: () -> bool"]].each do |written, changed|
      passed, printed = accepted(SIGNATURES.sub(written, changed))
      refute passed, changed
      assert_match(/declared .*is false/m, printed)
    end
  end

  def test_a_missing_predicate_is_refused
    refute accepted(SIGNATURES.sub("  def label?: () -> bool\n", "")).first
    refute accepted(SIGNATURES.sub("  def label_changed?: (?from: untyped, ?to: untyped) -> bool\n", "")).first
  end
end

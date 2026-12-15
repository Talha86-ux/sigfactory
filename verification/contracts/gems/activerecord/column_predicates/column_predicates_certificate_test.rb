# frozen_string_literal: true

# Holds the certificate of the column predicate contract to what it is
# for: Lean accepts signatures that declare each query predicate as
# `() -> bool` and each dirty predicate as
# `(?from: untyped, ?to: untyped) -> bool`, and refuses a wrong return
# type or a missing predicate, for a model of any number of columns. Each
# case runs `certify` and Lean on a made-up output folder, so it needs
# `lean` and no application.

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
  # A model with more names than the elaborator's `decide` can walk: 60
  # columns give 300 names in one theorem.
  WIDE = (1..60).map { "field_#{_1}" }
  def dirty_of(column) = ["#{column}_changed?", "#{column}_previously_changed?", "saved_change_to_#{column}?", "will_save_change_to_#{column}?"]

  def wide(signatures)
    certified("column_predicates",
      report: { models: [{ name: "Parcel", predicates: WIDE.map { "#{_1}?" }, dirty: WIDE.flat_map { dirty_of(_1) } }] },
      signatures:)
  end

  def wide_signatures
    lines = WIDE.flat_map do |column|
      ["  def #{column}?: () -> bool\n", *dirty_of(column).map { "  def #{_1}: (?from: untyped, ?to: untyped) -> bool\n" }]
    end
    "class ::Parcel\n#{lines.join}end\n"
  end

  def test_a_model_with_many_columns_is_accepted
    assert_equal [true, ""], wide(wide_signatures)
  end

  def test_a_wrong_predicate_among_many_is_refused
    ["  def field_1?: () -> bool\n", "  def saved_change_to_field_60?: (?from: untyped, ?to: untyped) -> bool\n"].each do |line|
      refute wide(wide_signatures.sub(line, "")).first, line
    end
    passed, printed = wide(wide_signatures.sub("def field_33_changed?: (?from: untyped, ?to: untyped) -> bool", "def field_33_changed?: () -> bool"))
    refute passed
    assert_match(/declared\b.*is false/m, printed)
  end


  # A predicate that the application writes with a long type is refused by
  # Lean, not by the text that holds it.
  def test_a_predicate_with_a_long_type_among_many_is_refused
    refute wide(wide_signatures.sub("def field_60?: () -> bool", "def field_60?: () -> #{LONG_TYPE}")).first
  end
end

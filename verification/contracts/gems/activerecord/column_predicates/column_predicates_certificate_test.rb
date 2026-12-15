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

  def test_valid_predicates_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a missing predicate" => [SIGNATURES.sub("  def label?: () -> bool\n", "")],
      "a missing dirty predicate" => [SIGNATURES.sub("  def label_changed?: (?from: untyped, ?to: untyped) -> bool\n", "")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  # The old test held these changes to the statement of the declared
  # predicates, so their refusal names that statement.
  def test_wrong_return_type_or_options_is_refused_by_the_statement_of_the_predicates
    assert_certificate(
      refused: /declared .*is false/m,
      "a wrong return type" => [SIGNATURES.sub("def label?: () -> bool", "def label?: () -> ::String")],
      "wrong options" => [SIGNATURES.sub("def label_changed?: (?from: untyped, ?to: untyped) -> bool", "def label_changed?: () -> bool")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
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

  def test_a_model_with_many_columns_is_accepted_and_a_wrong_predicate_among_many_is_refused
    assert_certificate(
      "a predicate missing among many" => [wide_signatures.sub("  def field_1?: () -> bool\n", "")]
    ) { |signatures = wide_signatures| wide(signatures) }
  end

  # Lean decides the declared statement of a wide model in the kernel.
  # With a name taken from the end of the list, or a long type in it, the
  # kernel refuses the proof of the false statement as an application
  # type mismatch of decide over declared, not with "is false".
  def test_a_dirty_predicate_missing_or_a_long_type_among_many_is_refused_by_the_kernel
    assert_certificate(
      refused: /\(kernel\) application type mismatch.*decide\s+\(declared/m,
      "a dirty predicate missing among many" => [wide_signatures.sub("  def saved_change_to_field_60?: (?from: untyped, ?to: untyped) -> bool\n", "")],
      # A predicate that the application writes with a long type is
      # refused by Lean, not by the text that holds it.
      "a predicate with a long type among many" => [wide_signatures.sub("def field_60?: () -> bool", "def field_60?: () -> #{LONG_TYPE}")]
    ) { |signatures = wide_signatures| wide(signatures) }
  end

  # The old test held this change to the statement of the declared
  # predicates, so its refusal names that statement.
  def test_wrong_options_among_many_are_refused_by_the_statement_of_the_predicates
    assert_certificate(
      refused: /declared\b.*is false/m,
      "wrong options among many" => [wide_signatures.sub("def field_33_changed?: (?from: untyped, ?to: untyped) -> bool", "def field_33_changed?: () -> bool")]
    ) { |signatures = wide_signatures| wide(signatures) }
  end
end

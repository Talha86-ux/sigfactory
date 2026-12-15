# frozen_string_literal: true

# Holds the certificate of the validation contract to what it is for:
# Lean accepts signatures whose overloads of `validates` are the
# validations of the report, each on a nullable string column, and
# refuses an overload of another column or option, one on a column of
# another type, and a validation left out. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class ValidationsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::Parcel
      def self.validates: (:label, presence: true, length: { maximum: ::Integer }) -> void
                        | (:code, uniqueness: true) -> void
      def label: () -> ::String?
      def code: () -> ::String?
    end
  RBS
  ROWS = [{ field: "label", options: %w[presence length] }, { field: "code", options: %w[uniqueness] }].freeze

  def accepted(signatures, rows = ROWS) = certified("validations", report: { models: [{ name: "Parcel", validations: rows }] }, signatures:)

  def test_the_overloads_of_the_validations_are_accepted_and_each_change_is_refused
    assert_certificate(
      "an overload on a column of another type" => { signatures: SIGNATURES.sub("def code: () -> ::String?", "def code: () -> ::Integer?") },
      "a validation left out: an overload gone from the rbs" => { signatures: SIGNATURES.sub(/\n +\| \(:code, uniqueness: true\) -> void/, "") },
      "a validation left out: a row that no overload states" => { rows: ROWS + [{ field: "label", options: %w[format] }] }
    ) { |signatures: SIGNATURES, rows: ROWS| accepted(signatures, rows) }
  end

  # Lean names the keyed statement that refuses an overload of another
  # column or option, so these changes are held to that statement.
  def test_an_overload_of_another_column_or_option_is_refused
    changes = ["(:label, presence: true, length: { maximum: ::String })", "(:weight, uniqueness: true)", "(:code, uniqueness: false)"]
    assert_certificate(refused: /validatedKey\b.*is false/m, **changes.to_h { [_1, [SIGNATURES.sub("(:code, uniqueness: true)", _1)]] }) do |signatures = SIGNATURES|
      accepted(signatures)
    end
  end

  # Columns as many as MANY. The contract types validates on string
  # columns alone, so an enum column, whose type text is long, is refused
  # by Lean, not by the text that holds it.
  FIELDS = (1..MANY).map { ["field_#{_1}", "::String?"] }.freeze

  def many(fields = FIELDS)
    overloads = fields.map { |field, _| "(:#{field}, presence: true) -> void" }
    "class ::Parcel\n  def self.validates: #{overloads.join("\n                    | ")}\n" \
      "#{fields.map { "  def #{_1}: () -> #{_2}\n" }.join}end\n"
  end

  def rows(fields = FIELDS) = fields.map { |field, _| { field:, options: %w[presence] } }

  def test_many_validations_are_accepted_and_a_validation_left_out_among_them_is_refused
    assert_certificate(
      "a validation left out among many" => { extra: [{ field: "field_1", options: %w[length] }] }
    ) { |fields: FIELDS, extra: []| accepted(many(fields), rows(fields) + extra) }
  end

  # Lean refuses this input with a kernel type mismatch on the validated
  # statement, not with the "is false" line that it prints for the smaller
  # inputs, so this change is held to that refusal.
  def test_a_validation_on_an_enum_among_many_is_refused
    kernel = /\(kernel\) application type mismatch\n  id \(Eq\.refl true\)\nargument has type\n  true = true\nbut function has type\n  decide\s+\(validated/
    assert_certificate(refused: kernel, "a validation on an enum among many" => { fields: FIELDS + [["phase", LONG_TYPE]] }) do |fields: FIELDS|
      accepted(many(fields), rows(fields))
    end
  end
end

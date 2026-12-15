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

  def test_the_overloads_of_the_validations_are_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_an_overload_of_another_column_or_option_is_refused
    ["(:label, presence: true, length: { maximum: ::String })", "(:weight, uniqueness: true)", "(:code, uniqueness: false)"].each do |changed|
      passed, printed = accepted(SIGNATURES.sub("(:code, uniqueness: true)", changed))
      refute passed, changed
      assert_match(/validated .*is false/m, printed)
    end
  end

  def test_an_overload_on_a_column_of_another_type_is_refused
    refute accepted(SIGNATURES.sub("def code: () -> ::String?", "def code: () -> ::Integer?")).first
  end

  def test_a_validation_left_out_is_refused
    refute accepted(SIGNATURES.sub(/\n +\| \(:code, uniqueness: true\) -> void/, "")).first
    refute accepted(SIGNATURES, ROWS + [{ field: "label", options: %w[format] }]).first
  end
end

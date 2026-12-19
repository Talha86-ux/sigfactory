# frozen_string_literal: true

# Lean holds the kinds the conformance saw give a value for each row to
# every kind the model knows, and each column the run typed to a kind
# it saw. Each change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "plucked_columns"

class PluckedColumnsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  KINDS = %w[integer bigint string text boolean datetime].freeze
  COLUMNS = [{ "model" => "Parcel", "column" => "weight", "kind" => "integer" }, { "model" => "Parcel", "column" => "label", "kind" => "string" }].freeze

  def certify(kinds: KINDS, columns: COLUMNS)
    certified("plucked_columns", report: { "observations" => { "kinds" => kinds }, "columns" => columns, "kinds" => kinds }, signatures: "")
  end

  def test_lean_holds_the_kinds_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a kind the conformance did not see give a value" => { kinds: KINDS - ["boolean"] },
      "no kind seen at all" => { kinds: [] }
    ) { |**changed| certify(**changed) }
  end

  def test_a_column_of_a_kind_the_conformance_did_not_see_is_refused
    taken, printed = certify(kinds: KINDS - ["text"], columns: [*COLUMNS, { "model" => "Parcel", "column" => "body", "kind" => "text" }])
    refute taken
    assert_match Contracts::ContractCase::REFUSED, printed
  end
end

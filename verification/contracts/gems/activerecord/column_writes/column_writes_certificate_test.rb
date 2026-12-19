# frozen_string_literal: true

# Lean holds what the conformance saw after each column write to the
# model, which changes the written column and the belongs_to keyed by it
# alone. Each change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "column_writes"

class ColumnWritesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::ColumnWrites

  def certify(**changed)
    certified("column_writes", report: { "observations" => CONTRACT::SEEN.merge(changed.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_the_reads_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a written column that read its old value" => { column: false },
      "another column that changed" => { other_column: false },
      "a belongs_to keyed elsewhere that loaded again" => { kept_target: false },
      "a belongs_to keyed by the column that kept its old target" => { new_target: false }
    ) { |**changed| certify(**changed) }
  end

  def test_a_read_the_conformance_did_not_make_stops_the_certificate
    assert_raises(KeyError) do
      certified("column_writes", report: { "observations" => CONTRACT::SEEN.except("nil_target") }, signatures: "")
    end
  end
end

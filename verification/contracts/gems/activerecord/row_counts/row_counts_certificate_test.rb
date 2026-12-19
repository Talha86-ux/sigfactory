# frozen_string_literal: true

# Lean runs the conformance's statements on its table and holds each
# count. Each change below makes a statement count another number, or
# takes one away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "row_counts"

class RowCountsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  COUNTS = Contracts::RowCounts::SEEN.fetch(:counts).transform_keys(&:to_s)

  def certify(counts: COUNTS)
    certified("row_counts", report: { "observations" => { "counts" => counts } }, signatures: "")
  end

  def test_lean_holds_each_count_and_each_change_is_refused
    assert_certificate(
      "a none that ran a statement" => { counts: COUNTS.merge("none_update" => 3) },
      "a delete of every matching row counted as one" => { counts: COUNTS.merge("unprepared_delete" => 1) },
      "an update that counted the rows it did not change" => { counts: COUNTS.merge("relation_update_unchanged" => 3) },
      "a statement not seen" => { counts: COUNTS.except("class_delete") }
    ) { |**changed| certify(**changed) }
  end
end

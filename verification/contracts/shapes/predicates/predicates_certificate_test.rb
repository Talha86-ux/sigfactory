# frozen_string_literal: true

# Lean holds each typed predicate's written return to its operation.
# Each change below writes another return, and Lean refuses it.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "predicates"

class PredicatesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ROWS = [{ "owner" => "Shelf", "name" => "franked?", "operation" => "any?", "result" => "bool" },
          { "owner" => "Shelf", "name" => "label_for", "operation" => "find", "result" => "::String?" }].freeze
  SIGNATURES = "class Shelf\n  def franked?: (::Stamp) -> bool\n  def label_for: (::Stamp) -> ::String?\nend\n"

  def certify(rows: ROWS, signatures: SIGNATURES)
    certified("predicates", report: { "rows" => rows }, signatures:)
  end

  def test_lean_holds_each_return_and_each_change_is_refused
    assert_certificate(
      "an any? written as untyped" => { signatures: SIGNATURES.sub("-> bool", "-> untyped") },
      "a find without its nil" => { signatures: SIGNATURES.sub("-> ::String?", "-> ::String"),
                                    rows: [ROWS.first, ROWS.last.merge("result" => "::String")] },
      "a find written apart from its result" => { signatures: SIGNATURES.sub("-> ::String?", "-> ::Integer?") }
    ) { |**changed| certify(**changed) }
  end
end

# frozen_string_literal: true

# Lean holds the guards the conformance saw and each reader the run
# wrote for a saved record. Each change below takes one of them away,
# and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "saved_belongs_to_readers"

class SavedBelongsToReadersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SAVED = [{ "written" => "::Shop?", "gives" => "::Shop" }].freeze

  def certify(guards: %w[not_null foreign_key], saved: SAVED)
    certified("saved_belongs_to_readers", report: { "observations" => { "guards" => guards }, "saved" => saved }, signatures: "")
  end

  def test_lean_holds_the_guards_and_the_readers_and_each_change_is_refused
    assert_certificate(
      "no NOT NULL guard" => { guards: %w[foreign_key] },
      "no foreign key guard" => { guards: %w[not_null] },
      "a saved reader that keeps its nil" => { saved: [{ "written" => "::Shop?", "gives" => "::Shop?" }] },
      "a saved reader of another class" => { saved: [{ "written" => "::Shop?", "gives" => "::Order" }] },
      "no reader" => { saved: [] }
    ) { |**changed| certify(**changed) }
  end
end

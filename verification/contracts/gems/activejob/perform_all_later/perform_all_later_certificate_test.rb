# frozen_string_literal: true

# Holds the certificate of the perform_all_later contract to what it is
# for: Lean accepts a written nil when each call the conformance ran gave
# nil, and refuses another written return type, and a run where a call
# gave a value. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class PerformAllLaterCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def certified_with(written: "nil", nested: nil)
    results = { taken: nil, refused: nil, nested:, held: nil }
    certified("perform_all_later", report: { observations: { results: } },
      signatures: "module ::ActiveJob\n  def self.perform_all_later: (*untyped) -> #{written}\nend\n")
  end

  def test_nil_written_and_seen_is_accepted
    assert_equal [true, ""], certified_with
  end

  def test_another_written_return_type_is_refused
    refute certified_with(written: "::Integer").first
  end

  def test_a_call_that_gave_a_value_is_refused
    refute certified_with(nested: 3).first
  end
end

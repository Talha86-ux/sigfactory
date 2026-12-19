# frozen_string_literal: true

# Lean holds what present? and blank? gave to their literal bodies, and
# the written signatures to the literal types. Each change below takes
# one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "record_presence"

class RecordPresenceCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = "module ActiveRecord\n  module Core\n    def present?: () -> true\n    def blank?: () -> false\n  end\nend\n"

  def certify(signatures = SIGNATURES, gave: [true, false])
    certified("record_presence", report: { "observations" => { "gave" => gave } }, signatures:)
  end

  def test_lean_holds_the_calls_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a present? that gave false" => { gave: [false, false] },
      "a blank? that gave true" => { gave: [true, true] },
      "one call missing" => { gave: [true] }
    ) { |**changed| certify(**changed) }
  end

  def test_a_written_bool_is_refused
    taken, printed = certify(SIGNATURES.sub("-> true", "-> bool"))
    refute taken
    assert_match Contracts::ContractCase::REFUSED, printed
  end
end

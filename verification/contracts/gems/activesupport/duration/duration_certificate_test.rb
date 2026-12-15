# frozen_string_literal: true

# Holds the certificate of the duration contract to what it is for: Lean
# accepts what the conformance measures on Active Support, and refuses a
# unit of another length, a unit that is gone, and a run where `ago` with
# no reference gave a plain Time under a zone. Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "duration"

class DurationCertificateTest < Minitest::Test
  include Contracts::ContractCase

  UNITS = Contracts::Duration::UNITS
  ORIGINS = Contracts::Duration::ORIGINS

  def accepted(units: UNITS, explicit: ORIGINS, implicit: ORIGINS)
    certified("duration", report: { observations: { units:, explicit:, implicit: } }, signatures: "")
  end

  def test_what_active_support_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a unit of another length" => { units: UNITS.merge("day" => 86_401) },
      "a unit that is gone" => { units: UNITS.except("days") },
      "a plain time under a zone" => { implicit: %w[time time] },
      "a zoned time for a plain reference" => { explicit: %w[zoned zoned] }
    ) { |**change| accepted(**change) }
  end
end

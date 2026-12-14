# frozen_string_literal: true

# Holds the certificate of the duration contract to what it is for: Lean
# accepts what the conformance measures on Active Support, and refuses a
# unit of another length, a unit that is gone, and a run where `ago` with
# no reference gave a plain Time under a zone. Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../certificate_case"
require_relative "duration"

class DurationCertificateTest < Minitest::Test
  include Contracts::CertificateCase

  UNITS = Contracts::Duration::UNITS
  ORIGINS = Contracts::Duration::ORIGINS

  def accepted(units: UNITS, explicit: ORIGINS, implicit: ORIGINS)
    certified("duration", report: { observations: { units:, explicit:, implicit: } }, signatures: "")
  end

  def test_what_active_support_gives_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_unit_of_another_length_is_refused
    taken, printed = accepted(units: UNITS.merge("day" => 86_401))
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_unit_that_is_gone_is_refused
    refute accepted(units: UNITS.except("days")).first
  end

  def test_a_plain_time_under_a_zone_is_refused
    refute accepted(implicit: %w[time time]).first
  end

  def test_a_zoned_time_for_a_plain_reference_is_refused
    refute accepted(explicit: %w[zoned zoned]).first
  end
end

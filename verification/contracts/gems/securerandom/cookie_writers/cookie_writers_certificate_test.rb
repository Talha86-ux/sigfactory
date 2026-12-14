# frozen_string_literal: true

# Holds the certificate of the cookie writer contract to what it is for:
# Lean accepts the return type that the class the conformance saw gives,
# and refuses one that lost the string, also when the report lost the same
# class, one that the RBS changed alone, and a length of hex that differs
# from the model. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "cookie_writers"

class CookieWritersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  LENGTHS = [{ "bytes" => 0, "length" => 0 }, { "bytes" => 16, "length" => 32 }].freeze

  def certified_with(observed: "String", written: "::String", lengths: LENGTHS)
    certified("cookie_writers", report: { hex: { fresh_class: observed, legacy_class: "Integer", lengths: } },
      signatures: "module ::SecureRandom\n  def self.hex: (?::Integer?) -> #{written}\nend\n")
  end

  def test_a_parcel_stamp_written_as_a_string_is_accepted
    assert_equal [true, ""], certified_with
  end

  # The contract writes the return type from one constant, and the report
  # keeps the class the conformance saw. Dropping the string from both
  # still leaves the checker's demand for that string, so Lean refuses.
  def test_a_stamp_taken_out_of_the_parcel_report_and_the_signature_is_refused
    taken, printed = certified_with(observed: "Integer", written: "::Integer")
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_stamp_changed_on_the_signature_alone_is_refused
    refute certified_with(written: "::Integer").first
  end

  def test_a_length_that_is_not_two_digits_a_byte_is_refused
    refute certified_with(lengths: [{ "bytes" => 16, "length" => 16 }]).first
  end
end

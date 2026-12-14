# frozen_string_literal: true

# Holds the certificate of the GlobalID contract to what it is for: Lean
# accepts what the conformance sees on GlobalID beside the signatures the
# contract writes, and refuses a parameter that is not the model's
# encoding, a `parse` written with no nil, and a `model_id` written as a
# String alone. Each case runs `certify` and Lean on a made-up output
# folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "global_id"

class GlobalIdCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SAMPLES = [["gid://parcel-post/Stamp/7", "Z2lkOi8vcGFyY2VsLXBvc3QvU3RhbXAvNw"]].freeze
  SIGNATURES = <<~RBS
    class ::GlobalID
      def self.parse: (::String | ::GlobalID) -> ::GlobalID?
      def app: () -> ::String
      def model_name: () -> ::String
      def model_id: () -> (::String | ::Array[::String])
      def to_s: () -> ::String
      def to_param: () -> ::String
    end
    module ::GlobalID::Identification
      def to_global_id: (?{ ?app: ::String }) -> ::GlobalID
      def to_gid: (?{ ?app: ::String }) -> ::GlobalID
      def to_gid_param: (?{ ?app: ::String }) -> ::String
    end
  RBS

  def accepted(samples: SAMPLES, signatures: SIGNATURES)
    certified("global_id", report: { kinds: Contracts::GlobalId::GIVES, samples: }, signatures:)
  end

  def test_what_global_id_gives_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_parameter_with_padding_is_refused
    taken, printed = accepted(samples: [["gid://parcel-post/Stamp/7", "Z2lkOi8vcGFyY2VsLXBvc3QvU3RhbXAvNw=="]])
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_parameter_of_another_uri_is_refused
    refute accepted(samples: [["gid://parcel-post/Stamp/8", SAMPLES.first.last]]).first
  end

  def test_a_parse_written_with_no_nil_is_refused
    refute accepted(signatures: SIGNATURES.sub("-> ::GlobalID?", "-> ::GlobalID")).first
  end

  def test_a_model_id_written_as_one_text_is_refused
    refute accepted(signatures: SIGNATURES.sub("(::String | ::Array[::String])", "::String")).first
  end
end

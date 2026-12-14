# frozen_string_literal: true

# Holds the certificate of the cookie contract to what it is for: Lean
# accepts the signatures that the conformance's observations give, and
# refuses a type taken out of both the report and the RBS, and a type
# changed in the RBS alone. Each case runs `certify` and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "cookies"

class CookiesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  JARS = %w[CookieJar PermanentCookieJar SignedKeyRotatingCookieJar EncryptedKeyRotatingCookieJar SignedKeyRotatingCookieJar]
    .map { "ActionDispatch::Cookies::#{_1}" }.freeze

  def accepted(jars: JARS, **changed)
    signatures = Contracts::Cookies::SIGNATURES.dup
    changed.each { |line, written| signatures.sub!(line, written) || raise("no line #{line}") }
    observation = { initial: ["parcel", nil, nil], in_memory: 42, after_wire: "42", signed_false: false,
      encrypted: ["stamp", 42], invalid: [nil, nil], jars: }
    certified("cookies", report: { observations: observation }, signatures: "class ::Parcel\nend\n#{signatures}")
  end

  PERMANENT = "    def permanent: () -> ::ActionDispatch::Cookies::PermanentCookieJar\n"

  def test_the_signatures_that_the_observations_give_are_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_jar_taken_out_of_both_the_report_and_the_rbs_is_refused
    jars = JARS.dup
    jars[1] = nil
    taken, printed = accepted(jars:, PERMANENT => "")
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_jar_changed_in_the_rbs_alone_is_refused
    refute accepted(PERMANENT => PERMANENT.sub("PermanentCookieJar", "CookieJar")).first
  end

  def test_a_header_that_never_gives_nil_in_the_rbs_alone_is_refused
    refute accepted("-> ::Hash[::String, ::String?]" => "-> ::Hash[::String, ::String]").first
  end
end

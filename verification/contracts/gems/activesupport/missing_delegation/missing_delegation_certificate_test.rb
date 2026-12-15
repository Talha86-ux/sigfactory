# frozen_string_literal: true

# Holds the certificate of the missing delegation contract to what it is
# for: Lean accepts the dispatch of each forwarding model with its nil
# policy, and the certificate refuses signatures where the declaration or
# a forwarded reader is not the one the rows say. Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"

class MissingDelegationCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def row(allow_nil: false, explicit: false, readers: { "dock" => "::String?" })
    { owner: "Parcel", reader: "crate", target: "Crate", allow_nil:, explicit_nil_policy: (true if explicit), readers: }.compact
  end

  CRATE = "class ::Crate\n  def dock: () -> ::String\nend\n"

  def accepted(rows, signatures) = certified("missing_delegation", report: { rows: }, signatures:)

  def test_strict_and_optional_forwarding_are_accepted
    strict = CRATE + "class ::Parcel\n  def self.delegate_missing_to: (:crate) -> void\n  def dock: () -> ::String\nend\n"
    assert_equal [true, ""], accepted([row(readers: { "dock" => "::String" })], strict)
    optional = CRATE + "class ::Parcel\n  def self.delegate_missing_to: (:crate, allow_nil: true) -> void\n  def dock: () -> (::String)?\nend\n"
    assert accepted([row(allow_nil: true, explicit: true, readers: { "dock" => "(::String)?" })], optional).first
  end

  def test_a_declaration_without_its_nil_policy_is_refused
    written = CRATE + "class ::Parcel\n  def self.delegate_missing_to: (:crate) -> void\n  def dock: () -> (::String)?\nend\n"
    error = assert_raises(RuntimeError) { accepted([row(allow_nil: true, explicit: true, readers: { "dock" => "(::String)?" })], written) }
    assert_match(/delegate_missing_to is written as/, error.message)
  end

  def test_a_reader_that_drops_nil_under_allow_nil_is_refused
    written = CRATE + "class ::Parcel\n  def self.delegate_missing_to: (:crate, allow_nil: true) -> void\n  def dock: () -> ::String\nend\n"
    error = assert_raises(RuntimeError) { accepted([row(allow_nil: true, explicit: true, readers: { "dock" => "::String" })], written) }
    assert_match(/Parcel#dock is written as/, error.message)
  end


  # Forwarding models as many as MANY, one of them with a reader whose type
  # text is long.
  OWNERS = (1..MANY).map { "Parcel#{_1}" }.freeze

  def test_many_forwarding_models_are_accepted
    crate = "class ::Crate\n  def dock: () -> ::String\n  def phase: () -> #{LONG_TYPE}\nend\n"
    owners = OWNERS.map do |owner|
      "class ::#{owner}\n  def self.delegate_missing_to: (:crate) -> void\n  def dock: () -> ::String\n  def phase: () -> #{LONG_TYPE}\nend\n"
    end
    rows = OWNERS.map { row(readers: { "dock" => "::String", "phase" => LONG_TYPE }).merge(owner: _1) }
    assert_equal [true, ""], accepted(rows, crate + owners.join)
  end
end

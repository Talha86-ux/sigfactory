# frozen_string_literal: true

# Lean holds each typed attribute's reader to its kind's cast. Each
# change below writes a reader of another type, or takes the attributes
# away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "virtual_attributes"

class VirtualAttributesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ATTRIBUTES = [{ "name" => "tally", "kind" => "integer" }, { "name" => "sealed", "kind" => "boolean" }].freeze
  SIGNATURES = "class Parcel\n  def tally: () -> ::Integer?\n  def tally=: (::Integer?) -> void\n" \
               "  def sealed: () -> bool?\n  def sealed=: (bool?) -> void\nend\n"

  def certify(attributes: ATTRIBUTES, signatures: SIGNATURES)
    certified("virtual_attributes", report: { "models" => [{ "name" => "Parcel", "attributes" => attributes }] }, signatures:)
  end

  def test_lean_holds_each_reader_and_each_change_is_refused
    assert_certificate(
      "an integer reader written as a String" => { signatures: SIGNATURES.sub("tally: () -> ::Integer?", "tally: () -> ::String?") },
      "a boolean reader written as untyped" => { signatures: SIGNATURES.sub("sealed: () -> bool?", "sealed: () -> untyped") },
      "a kind the model does not hold" => { attributes: [{ "name" => "tally", "kind" => "decimal" }] },
      "no attribute" => { attributes: [] }
    ) { |**changed| certify(**changed) }
  end
end

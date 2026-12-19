# frozen_string_literal: true

# Lean holds what the conformance read of each stored delegate to the
# model of delegated_type's predicates and readers. Each change below
# takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "delegated_types"

class DelegatedTypesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::DelegatedTypes
  ANSWERS = CONTRACT::SEEN.fetch("answers")

  def certify(changed = {})
    certified("delegated_types", report: { "observations" => CONTRACT::SEEN.merge("answers" => ANSWERS.merge(changed)) }, signatures: "")
  end

  def test_lean_holds_the_readers_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a reader that gave a record of a class outside the list" => { sack: [true, "SigfactorySack", false, "NilClass", "SigfactorySack"] },
      "a reader that gave nil while its predicate held" => { carton: [true, "NilClass", false, "NilClass", "SigfactoryCarton"] },
      "a reader that gave a record while its predicate did not hold" => { none: [false, "SigfactoryCarton", false, "NilClass", "NilClass"] },
      "two predicates that held at once" => { pouch: [true, "SigfactoryParcels::Pouch", true, "SigfactoryParcels::Pouch", "SigfactoryParcels::Pouch"] }
    ) { |**changed| certify(changed.transform_keys(&:to_s)) }
  end

  def test_a_delegate_the_conformance_did_not_read_stops_the_certificate
    assert_raises(KeyError) do
      certified("delegated_types", report: { "observations" => CONTRACT::SEEN.merge("answers" => ANSWERS.except("crate")) }, signatures: "")
    end
  end
end

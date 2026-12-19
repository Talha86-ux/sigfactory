# frozen_string_literal: true

# Lean holds the class errors gave on each kind of record to the class an
# Errors is, and to the class the written signature returns. Each change
# below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "model_errors"

class ModelErrorsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::ModelErrors
  SIGNATURES = "module ActiveModel\n  class Errors\n  end\n  module Validations\n    def errors: () -> ::ActiveModel::Errors\n  end\nend\n"

  def report(**changed)
    { "observations" => CONTRACT::SEEN.merge(changed.transform_keys(&:to_s)) }
  end

  def certify(signatures = SIGNATURES, **changed) = certified("model_errors", report: report(**changed), signatures:)

  def test_lean_holds_the_classes_to_the_model_and_each_change_is_refused
    classes = CONTRACT::SEEN["classes"]
    assert_certificate(
      "a read after reload that gave nil" => { classes: [*classes[0, 4], "NilClass"] },
      "no kind of record read" => { classes: [] },
      "a dup that shared its original's errors" => { dup_shares: true }
    ) { |**changed| certify(**changed) }
  end

  def test_a_written_signature_of_another_class_is_refused
    taken, printed = certify(SIGNATURES.sub("-> ::ActiveModel::Errors", "-> ::ActiveModel::Errors?"))
    refute taken
    assert_match Contracts::ContractCase::REFUSED, printed
  end
end

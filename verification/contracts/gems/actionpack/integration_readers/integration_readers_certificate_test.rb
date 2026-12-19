# frozen_string_literal: true

# Lean holds what the conformance saw to the model of the integration
# runner: it answers each name the gem declares on it, in order. Each
# change below takes a name away or adds one, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integration_readers"

class IntegrationReadersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ANSWERED = %w[request response session flash process].freeze

  def report(answered = ANSWERED) = { "observations" => { "answers" => answered } }

  def test_lean_holds_the_names_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a runner that does not answer flash" => [ANSWERED - ["flash"]],
      "a runner that answers another name" => [ANSWERED + ["cookies"]]
    ) { |*answered| certified("integration_readers", report: report(*answered), signatures: "") }
  end

  def test_no_observation_stops_the_writer
    assert_raises(KeyError) { certified("integration_readers", report: { "observations" => {} }, signatures: "") }
  end
end

# frozen_string_literal: true

# Lean holds what the conformance saw to the model of a mailer's class
# call: it gives a MessageDelivery, which runs the instance action with
# the arguments of the call. Another class is refused.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "mailer_actions"

class MailerActionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(delivery = "ActionMailer::MessageDelivery") = { "observations" => { "delivery" => delivery } }

  def test_lean_holds_the_delivery_to_the_model_and_another_class_is_refused
    assert_certificate("a class call that gives the mail itself" => ["Mail::Message"]) do |*delivery|
      certified("mailer_actions", report: report(*delivery), signatures: "")
    end
  end

  def test_no_observation_stops_the_writer
    assert_raises(KeyError) { certified("mailer_actions", report: { "observations" => {} }, signatures: "") }
  end
end

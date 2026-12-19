# frozen_string_literal: true

# Lean holds what the conformance saw to the model of a mailer's message:
# mail, message inside an action, and Mail.new each give the class of the
# message initialize made. Each change below takes one away, and Lean
# refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "mailer_mail"

class MailerMailCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(**changed)
    { "observations" => { "classes" => Contracts::MailerMail::CLASSES.merge(changed.transform_keys(&:to_s)) } }
  end

  def test_lean_holds_the_classes_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a message inside the action that is a NullMail" => { "ActionMailer::Base#message": "ActionMailer::Base::NullMail" },
      "a mail that gives another class" => { "ActionMailer::Base#mail": "String" }
    ) { |**changed| certified("mailer_mail", report: report(**changed), signatures: "") }
  end

  def test_a_row_the_conformance_did_not_hand_over_stops_the_writer
    classes = Contracts::MailerMail::CLASSES.except("Mail.new")
    assert_raises(KeyError) { certified("mailer_mail", report: { "observations" => { "classes" => classes } }, signatures: "") }
  end
end

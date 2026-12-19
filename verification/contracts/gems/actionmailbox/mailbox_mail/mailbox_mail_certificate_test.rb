# frozen_string_literal: true

# Lean holds what the conformance saw to the model of a mailbox's mail:
# inbound_email gives an InboundEmail, and mail and each method under it
# give a Mail::Message. Each change below takes one away, and Lean
# refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "mailbox_mail"

class MailboxMailCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def report(**changed)
    { "observations" => { "classes" => Contracts::MailboxMail::CLASSES.merge(changed.transform_keys(&:to_s)) } }
  end

  def test_lean_holds_the_classes_to_the_model_and_each_change_is_refused
    assert_certificate(
      "an inbound_email that gives the mail" => { "ActionMailbox::Base#inbound_email": "Mail::Message" },
      "a mail that gives its source" => { "ActionMailbox::InboundEmail#mail": "String" }
    ) { |**changed| certified("mailbox_mail", report: report(**changed), signatures: "") }
  end

  def test_a_row_the_conformance_did_not_hand_over_stops_the_writer
    classes = Contracts::MailboxMail::CLASSES.except("Mail.new")
    assert_raises(KeyError) { certified("mailbox_mail", report: { "observations" => { "classes" => classes } }, signatures: "") }
  end
end

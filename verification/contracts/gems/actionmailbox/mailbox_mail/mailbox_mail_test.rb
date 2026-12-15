# frozen_string_literal: true

# What the mailbox mail contract writes on a made-up run, and that it
# writes nothing with no mailbox in the signatures, when no conformance
# ran, or when the conformance saw another answer. The shop has no
# mailbox, so its run never reaches the signatures.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "mailbox_mail"

class MailboxMailTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  MAILBOX = "#{BEFORE}class ::ActionMailbox::Base\nend\n".freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/action_mailbox/base.rb" => { gem: "actionmailbox-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::MailboxMail::SEEN.transform_keys(&:to_sym)

  def test_a_mailbox_gets_its_inbound_email_and_its_mail
    text, report = written("mailbox_mail", text: MAILBOX, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "class ::ActionMailbox::Base\n  def inbound_email: () -> ::ActionMailbox::InboundEmail\n  def mail: () -> ::Mail::Message\nend\n"
    assert_equal Contracts::MailboxMail.assumptions, report[:assumptions]
  end

  def test_no_mailbox_leaves_the_signatures_as_they_are
    text, = written("mailbox_mail", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [MAILBOX, { unresolved: "no conformance ran" }], written("mailbox_mail", text: MAILBOX)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { classes: SEEN[:classes].merge("Mail.new" => "Mail::Part") }
    assert_raises(RuntimeError) { written("mailbox_mail", text: MAILBOX, sources: SOURCES, seen:) }
  end
end

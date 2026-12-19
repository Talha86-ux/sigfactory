# frozen_string_literal: true

# What the mailer mail contract writes on a made-up run, and that it
# writes nothing with no mailer in the signatures, when no conformance
# ran, or when the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "mailer_mail"

class MailerMailTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  MAILER = "#{BEFORE}class ::ActionMailer::Base\nend\n".freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/action_mailer/base.rb" => { gem: "actionmailer-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::MailerMail::SEEN.transform_keys(&:to_sym)

  def test_a_mailer_gets_its_message_and_its_mail
    text, report = written("mailer_mail", text: MAILER, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "class ::ActionMailer::Base\n  def message: () -> ::Mail::Message\n" \
                          "  def mail: (?untyped headers) ?{ (untyped) -> untyped } -> ::Mail::Message\n" \
                          "  def headers: (::Hash[untyped, untyped]) -> ::Hash[untyped, untyped] | () -> ::Mail::Message\nend\n"
    assert_equal Contracts::MailerMail.assumptions, report[:assumptions]
  end

  def test_no_mailer_leaves_the_signatures_as_they_are
    text, = written("mailer_mail", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [MAILER, { unresolved: "no conformance ran" }], written("mailer_mail", text: MAILER)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { classes: SEEN[:classes].merge("ActionMailer::Base#message" => "ActionMailer::Base::NullMail") }
    assert_raises(RuntimeError) { written("mailer_mail", text: MAILER, sources: SOURCES, seen:) }
  end
end

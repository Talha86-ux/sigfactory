# frozen_string_literal: true

# The contract of the mail a mailer action makes: `mail` and `message`
# inside an ActionMailer::Base subclass give the Mail::Message that the
# mailer made when it was created. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads what the conformance saw and writes
# signatures. It loads no gem of the application;
# mailer_mail_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class MailerMail < Contract
    about "The mail of a mailer action: message is the Mail::Message the mailer made with Mail.new, and mail fills it and gives it."
    after "mailbox_mail"

    stands_on "actionmailer",
      "lib/action_mailer/base.rb" => [
        "ActionMailer::Base#initialize: @_message = Mail.new",
        "ActionMailer::Base#process: @_message = NullMail.new unless @_mail_was_called",
        "ActionMailer::Base#mail: return message if @_mail_was_called && headers.blank? && !block",
        "ActionMailer::Base#mail: create_parts_from_responses(message, responses)"
      ]
    stands_on "mail", "lib/mail/mail.rb" => ["Mail.new: Message.new(args, &block)"]
    at_run_time "the mailer's message", assumed: "the app reads mail and message of a mailer inside its action, while process runs it: " \
      "process writes an ActionMailer::Base::NullMail to @_message after an action that never called mail, and a mailer made with new " \
      "and never processed holds the message it made; and the app never calls process or message= through a name built at run time, " \
      "which sigfactory cannot see"
    at_run_time "the headers and the templates", free: "mail takes any headers and renders any templates, and the type says only " \
      "that it gives the mailer's Mail::Message, not what the message holds"
    # It makes a mailer in the booted application and runs its actions.
    observed_by "mailer_mail_conformance"
    assumes "a mailer's mail and message are read inside its action, while process runs it",
      "no file of the application defines mail or message again on a mailer"

    # The types the gem ships, which the pipeline writes too.
    MESSAGE_TYPE = "() -> ::Mail::Message"
    MAIL_TYPE = "(?untyped headers) ?{ (untyped) -> untyped } -> ::Mail::Message"
    MESSAGE = "ActionMailer::Base#message"

    # message is Ruby's own reader of @_message, which attr_internal makes.
    # initialize writes Mail.new there, which gives Message.new. process
    # writes a NullMail after an action that did not call mail, and
    # message=, which attr_internal makes beside the reader, writes what it
    # is given: both are public, so a call of either in the app takes the
    # type away, and the assumption says the reads come before process
    # ends.
    gives MESSAGE, MESSAGE_TYPE, reads: "@_message",
      by: ["ActionMailer::Base#initialize", "ActionMailer::Base#process", "Mail.new"], writers: ["process", "message="]

    # mail gives message on each of its two ends, after it fills it.
    gives "ActionMailer::Base#mail", MAIL_TYPE, by: ["ActionMailer::Base#mail", "Mail.new"], through: MESSAGE

    # headers with no argument, or a nil or false one, gives the message.
    # With any other argument it hands it to the message's headers, which
    # walks it with each_pair and gives what each_pair gives, so the result
    # is whatever the argument's each_pair returns: the hash for a Hash, the
    # parameters for Action Controller's parameters. An untyped argument
    # reaches the one-argument end, so that end stays untyped.
    stands_on "actionmailer", "lib/action_mailer/base.rb" => ["ActionMailer::Base#headers: @_message.headers(args)"]
    stands_on "mail", "lib/mail/message.rb" => ["Mail::Message#headers: hash.each_pair do |k,v|"]
    HEADERS_TYPE = "(untyped) -> untyped | () -> ::Mail::Message"
    gives "ActionMailer::Base#headers", HEADERS_TYPE, by: ["ActionMailer::Base#headers", "Mail::Message#headers", "Mail.new"], through: MESSAGE

    # What the conformance must see: the class of what each typed method
    # and each method under them gave.
    CLASSES = {
      "ActionMailer::Base#mail" => "Mail::Message", "ActionMailer::Base#message" => "Mail::Message", "Mail.new" => "Mail::Message",
      "ActionMailer::Base#headers" => "Hash", "ActionMailer::Base#headers()" => "Mail::Message"
    }.freeze
    SEEN = { "classes" => CLASSES }.freeze

# Lean holds what the conformance saw to the model: mail, message
# inside an action, and Mail.new each gave the class of the message
# initialize made. The rows are the keys of CLASSES, so a row the
# conformance did not hand over stops here, and a class other than
# the two the model names is written as another one, so Lean refuses
# it rather than Ruby.
TAGS = { "Mail::Message" => "mail_message", "ActionMailer::Base::NullMail" => "null_mail" }.freeze

def self.certify(lean, report, _signatures)
  seen = report.fetch("observations").fetch("classes")
  lean.decide "agrees", lean.list(CLASSES.keys.map { lean.tag(TAGS.fetch(seen.fetch(_1), "other")) }),
    about: "mail, message inside an action, and Mail.new gave the class of the message initialize made."
end

def self.write(page)
      page.observed(**SEEN)
      return unless page.text.match?(/^class ::ActionMailer::Base\b/)

      page.add("class ::ActionMailer::Base\n  def message: #{MESSAGE_TYPE}\n  def mail: #{MAIL_TYPE}\n  def headers: #{HEADERS_TYPE}\nend\n")
    end
  end
end

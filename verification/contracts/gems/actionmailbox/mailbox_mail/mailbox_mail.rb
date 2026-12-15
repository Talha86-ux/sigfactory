# frozen_string_literal: true

# The contract of the mail a mailbox reads: `mail` inside an
# ActionMailbox::Base subclass gives the Mail::Message that its inbound
# email parsed from the source. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads what the conformance saw and writes
# signatures. It loads no gem of the application;
# mailbox_mail_conformance.rb does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class MailboxMail < Contract
    about "The mail of a mailbox: inbound_email is the ActionMailbox::InboundEmail the mailbox was made with, and mail the Mail::Message parsed from its source."
    after "request_and_response"

    stands_on "actionmailbox",
      "lib/action_mailbox/base.rb" => ["ActionMailbox::Base#initialize: @inbound_email = inbound_email"],
      "app/models/action_mailbox/inbound_email.rb" => ["ActionMailbox::InboundEmail#mail: @mail ||= Mail.from_source(source)"],
      "lib/action_mailbox/mail_ext/from_source.rb" => ["Mail.from_source: Mail.new Mail::Utilities.binary_unsafe_to_crlf(source.to_s)"],
      # Two other classes of the gem write a variable of the same name on
      # objects of their own. The builder of the shipped types reads every
      # def of the gem that writes it, so their bodies are read too.
      "app/models/action_mailbox/inbound_email/incineratable/incineration.rb" =>
        ["ActionMailbox::InboundEmail::Incineratable::Incineration#initialize: @inbound_email = inbound_email"],
      "app/controllers/rails/conductor/action_mailbox/inbound_emails_controller.rb" =>
        ["Rails::Conductor::ActionMailbox::InboundEmailsController#show: @inbound_email = ActionMailbox::InboundEmail.find(params[:id])"]
    stands_on "mail", "lib/mail/mail.rb" => ["Mail.new: Message.new(args, &block)"]
    # The method that a `delegate` line becomes is written by these two.
    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    at_run_time "the mailbox's inbound email", assumed: "a mailbox is made by Action Mailbox, by its router or its test helper, " \
      "with an ActionMailbox::InboundEmail; a mailbox that the app makes with new holds whatever it was given; " \
      "the app never writes @mail of an inbound email; and it never calls show of the conductor's controller or writes @inbound_email " \
      "through a name built at run time, which sigfactory cannot see"
    at_run_time "the email's source", free: "the source is any text, and Mail.new parses any text into a Mail::Message, " \
      "so what the message holds is the Mail gem's types, not the source's"
    # It parses a made-up email in a made-up Rails application.
    observed_by "mailbox_mail_conformance", on: :archives
    assumes "Action Mailbox makes each mailbox with the inbound email it routes",
      "no file of the application defines mail or inbound_email again on a mailbox or an inbound email"

    # The types the gem ships, which the pipeline writes too.
    INBOUND_EMAIL_TYPE = "() -> ::ActionMailbox::InboundEmail"
    MAIL_TYPE = "() -> ::Mail::Message"
    # The parameters of a delegate line's def, as the skeleton writes them:
    # generate writes (...) when it cannot read the target's method.
    SHAPE = "(*untyped, **untyped)"
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze
    INBOUND_EMAIL = "ActionMailbox::Base#inbound_email"

    # inbound_email is Ruby's own reader that attr_reader makes. Every def
    # of the gem that writes a variable of its name is in by:. Only
    # Base#initialize writes it on a mailbox; show of the conductor's
    # controller is public, so writers: names it, and the gem withholds
    # the type where the app calls a method of that name.
    gives INBOUND_EMAIL, INBOUND_EMAIL_TYPE, reads: "@inbound_email",
      by: ["ActionMailbox::Base#initialize", "ActionMailbox::InboundEmail::Incineratable::Incineration#initialize",
           "Rails::Conductor::ActionMailbox::InboundEmailsController#show"],
      writers: ["show"]
    # mail is a delegate line that calls mail on the inbound email, which
    # parses the source once with Mail.from_source, and that is Mail.new,
    # which gives Message.new.
    gives "ActionMailbox::Base#mail", MAIL_TYPE, defined_by: "delegate :mail, :delivered!, :bounced!, to: :inbound_email", shape: SHAPE,
      by: [*DELEGATE, "ActionMailbox::InboundEmail#mail", "Mail.from_source", "Mail.new"], through: INBOUND_EMAIL

    # What the conformance must see: the class of what each typed method
    # and each method under them gave.
    CLASSES = {
      "ActionMailbox::Base#inbound_email" => "ActionMailbox::InboundEmail", "ActionMailbox::Base#mail" => "Mail::Message",
      "ActionMailbox::InboundEmail#mail" => "Mail::Message", "Mail.from_source" => "Mail::Message", "Mail.new" => "Mail::Message"
    }.freeze
    SEEN = { "classes" => CLASSES }.freeze

    def self.write(page)
      page.observed(**SEEN)
      return unless page.text.match?(/^class ::ActionMailbox::Base\b/)

      page.add("class ::ActionMailbox::Base\n  def inbound_email: #{INBOUND_EMAIL_TYPE}\n  def mail: #{MAIL_TYPE}\nend\n")
    end
  end
end

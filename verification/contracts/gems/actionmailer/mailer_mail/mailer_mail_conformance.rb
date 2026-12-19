# frozen_string_literal: true

# Makes a mailer of its own in the booted application and runs its
# actions as Action Mailer does. It hands the contract the class of what
# each method the contract types, and each method under them, gave.

require_relative "../../../conformance"

module MailerMailConformance
end

Contracts::Conformance.run("mailer_mail", plan: :required) do |check|
  require "action_mailer"

  seen = {}
  mailer = Class.new(ActionMailer::Base) do
    default from: "parcels@example.com"

    define_method(:notice) do |copy|
      seen["inside"] = message.class.name
      given = { "X-Parcel" => "1" }
      seen["headers"] = [headers(given), given, headers, headers(nil), headers(false)]
      made = mail(to: copy ? "copies@example.com" : "customer@example.com", subject: "Parcel") { |format| format.text { render plain: "Where is it?" } }
      seen["mail"] = made
      seen["again"] = mail
      made
    end
    define_method(:silent) { seen["silent"] = message.class.name }
  end
  MailerMailConformance.const_set(:ParcelMailer, mailer)

  classes = check.observing do
    noticed = mailer.new.tap { _1.process(:notice, false) }
    silent = mailer.new.tap { _1.process(:silent) }
    check.holds("mail gives the message the mailer made, filled") { seen["mail"].equal?(noticed.message) && seen["mail"].subject == "Parcel" }
    check.holds("headers with a hash gives that hash, and with none, nil, or false the message") do
      given, hash, plain, nothing, refused = seen["headers"]
      given.equal?(hash) && [plain, nothing, refused].all? { _1.equal?(noticed.message) } && noticed.message["X-Parcel"].to_s == "1"
    end
    check.holds("mail called again with no headers gives the same message") { seen["again"].equal?(seen["mail"]) }
    check.holds("inside an action that never calls mail, message is the one the mailer made") { seen["silent"] == "Mail::Message" }
    check.holds("after an action that never calls mail, process leaves a NullMail") { silent.message.instance_of?(ActionMailer::Base::NullMail) }
    # attr_internal makes message, so Ruby names Active Support's line for
    # it; its owner says that it is Action Mailer's reader.
    check.holds("mail is the method of the locked Action Mailer, and message its reader") do
      base = File.join(Gem.loaded_specs.fetch("actionmailer").full_gem_path, "lib/action_mailer/base.rb")
      mail = mailer.instance_method(:mail)
      mail.owner == ActionMailer::Base && mail.source_location&.first == base && mailer.instance_method(:message).owner == ActionMailer::Base
    end
    { "ActionMailer::Base#mail" => seen["mail"].class.name, "ActionMailer::Base#message" => seen["inside"], "Mail.new" => Mail.new.class.name,
      "ActionMailer::Base#headers" => seen["headers"][0].class.name, "ActionMailer::Base#headers()" => seen["headers"][2].class.name }
  end
  check.saw(classes:)
end

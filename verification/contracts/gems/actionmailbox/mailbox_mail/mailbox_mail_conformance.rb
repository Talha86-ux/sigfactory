# frozen_string_literal: true

# Makes a mailbox of an inbound email in a made-up Rails application and
# reads its mail. It hands the contract the class of what each method the
# contract types, and each method under them, gave.
#
# It runs on the archives: the form installs the locked actionmailbox,
# mail, and activesupport for a child Ruby, and the rest of the Rails of
# the lock must be installed already. A Rails that the lock takes from git
# is no installed gem, and the conformance is then unresolved.
# Only locked gems may supply optional image libraries or dependencies
# of the job and storage engines in the child.

require_relative "../../../conformance"

module MailboxMailConformance
  RAILS = %w[railties activerecord activemodel actionpack actionview activejob activestorage].freeze
  SOURCE = "From: sender@example.com\r\nTo: inbox@example.com\r\nSubject: Parcel\r\n\r\nWhere is my parcel?\r\n"

  def self.raises?(error)
    yield
    false
  rescue error
    true
  end
end

Contracts::Conformance.run("mailbox_mail", on: :archives, locked_only: true, installed: MailboxMailConformance::RAILS) do |check|
  ENV["RAILS_ENV"] = "test"
  ENV.delete("DATABASE_URL")
  require "tmpdir"
  require "logger"
  require "rails"
  require "active_record/railtie"
  require "active_storage/engine"
  require "action_mailbox/engine"

  # Loading the record needs an adapter name even though the mailbox
  # never opens a connection. Refuse a checkout in this private app so
  # no driver or database from outside the lock can take part.
  adapter = Class.new(ActiveRecord::ConnectionAdapters::AbstractAdapter) do
    def self.new(...)
      raise "The mailbox must read its source without a database"
    end
  end
  MailboxMailConformance.const_set(:OfflineAdapter, adapter)
  ActiveRecord::ConnectionAdapters.register("offline", "MailboxMailConformance::OfflineAdapter")

  # The application's root is a folder of this run: the folder of the
  # installed gems may be shared with another run, so nothing is written
  # there.
  Dir.mktmpdir("sigfactory-mailbox-") do |root|
    Dir.mkdir(File.join(root, "config"))
    File.write(File.join(root, "config/database.yml"), "test:\n  adapter: offline\n")
    app = Class.new(Rails::Application)
    MailboxMailConformance.const_set(:Application, app)
    app.config.root = root
    app.config.eager_load = false
    app.config.logger = Logger.new(nil)
    app.config.secret_key_base = "sigfactory-synthetic-mailbox-app-secret"
    app.config.active_storage.service = nil
    app.initialize!

    # The inbound email is never saved: the mailbox reads its source, which
    # the record downloads from storage once and keeps. The conformance
    # gives it the source it would have downloaded.
    email = ActionMailbox::InboundEmail.allocate
    email.instance_variable_set(:@source, MailboxMailConformance::SOURCE)
    mailbox = Class.new(ActionMailbox::Base).new(email)
    classes = check.observing do
      {
        "ActionMailbox::Base#inbound_email" => mailbox.inbound_email.class.name, "ActionMailbox::Base#mail" => mailbox.mail.class.name,
        "ActionMailbox::InboundEmail#mail" => email.mail.class.name, "Mail.from_source" => Mail.from_source("").class.name,
        "Mail.new" => Mail.new.class.name
      }
    end
    check.holds("a mailbox reads the inbound email it was made with") { mailbox.inbound_email.equal?(email) }
    check.holds("a mailbox's mail is its inbound email's, parsed once") { mailbox.mail.equal?(email.mail) && email.mail.equal?(email.mail) }
    check.holds("the mail holds the source's headers") { mailbox.mail.subject == "Parcel" && mailbox.mail.from == ["sender@example.com"] }
    check.holds("Mail.from_source parses any text") { Mail.from_source(nil).instance_of?(Mail::Message) && Mail.from_source("not a mail").instance_of?(Mail::Message) }
    check.holds("mail takes no argument") { MailboxMailConformance.raises?(ArgumentError) { mailbox.mail(1) } }
    check.holds("mail of a mailbox is the one of the delegate line in the locked Action Mailbox") do
      base = File.join(Gem.loaded_specs.fetch("actionmailbox").full_gem_path, "lib/action_mailbox/base.rb")
      mailbox.method(:mail).owner == ActionMailbox::Base && mailbox.method(:mail).source_location&.first == base
    end
    check.holds("the mailbox reads its source without opening a database") { !ActiveRecord::Base.connected? }
    check.saw(classes:)
  end
end

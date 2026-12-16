# frozen_string_literal: true

# Exercise lazy dispatch on a mailer of our own. No message leaves it.
require_relative "../../../conformance"

module MailerActionsConformance
end

Contracts::Conformance.run("mailer_actions", plan: :required) do |check|
  require "action_mailer"
  calls = []
  mailer = Class.new(ActionMailer::Base) do
    define_method(:parcel) { |order, copy:| calls << [order, copy] }
    private
    define_method(:stamp) {}
  end
  MailerActionsConformance.const_set(:ShopMailer, mailer)
  delivery = check.observing do
    check.holds("only the public action answers on the class") do
      mailer.respond_to?(:parcel) && !mailer.respond_to?(:stamp) && mailer.action_methods.include?("parcel")
    end
    result = mailer.parcel(3, copy: true)
    check.holds("the delivery waits for the message") { calls.empty? }
    result.message
    check.holds("the instance receives both arguments once") { calls == [[3, true]] }
    result
  end
  check.saw(delivery: delivery.class.name)
end

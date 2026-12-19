# frozen_string_literal: true

# Prove that a class call names an instance action. The gem reads the
# actions and view folders from Rails. This contract reads no app code.
require_relative "../../../contract"

module Contracts
  class MailerActions < Contract
    about "A missing class method named by action_methods builds a delivery for the instance action."
    after "mailer_mail"
    stands_on "actionmailer",
      "lib/action_mailer/base.rb" => [
        "ActionMailer::Base::<<self#method_missing: MessageDelivery.new(self, method_name, ...)",
        "ActionMailer::Base::<<self#respond_to_missing?: action_methods.include?(method.name) || super",
        "ActionMailer::Base::<<self#action_methods: methods = super"
      ],
      "lib/action_mailer/message_delivery.rb" => [
        "ActionMailer::MessageDelivery#initialize: @mailer_class, @action, @args = mailer_class, action, args",
        "ActionMailer::MessageDelivery#processed_mailer: mailer.process @action, *@args"
      ]
    stands_on "actionpack", "lib/abstract_controller/base.rb" => [
      [["AbstractController::Base::<<self#action_methods: methods = public_instance_methods(true) - internal_methods"],
       ["AbstractController::Base::<<self#action_methods: @action_methods ||= action_method_symbols.map(&:name).to_set.freeze",
        "AbstractController::Base::<<self#action_method_symbols: public_instance_methods(true) - internal_methods"]]
    ]
    at_run_time "the actions and their view prefixes", free: "Rails supplies both lists when the gem reads the mailer"
    observed_by "mailer_actions_conformance"
    assumes "The mailer keeps Rails dispatch and its view paths after boot"
    BY = %w[
      ActionMailer::Base::<<self#method_missing
      ActionMailer::Base::<<self#respond_to_missing?
      ActionMailer::Base::<<self#action_methods
      AbstractController::Base::<<self#action_methods
      AbstractController::Base::<<self#action_method_symbols
      ActionMailer::MessageDelivery#initialize
      ActionMailer::MessageDelivery#processed_mailer
    ].freeze
    forwards BY.first, by: BY

# Lean holds what the conformance saw to the model: the class call
# gave a MessageDelivery. Another class is written as another one, so
# Lean refuses it rather than Ruby.
def self.certify(lean, report, _signatures)
  seen = report.fetch("observations").fetch("delivery")
  lean.decide "agrees", lean.tag(seen == "ActionMailer::MessageDelivery" ? "message_delivery" : "other"),
    about: "A class call that names an action gave a MessageDelivery."
end

def self.write(page)
      page.observed(delivery: "ActionMailer::MessageDelivery")
    end
  end
end

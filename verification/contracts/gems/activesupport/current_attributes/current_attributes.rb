# frozen_string_literal: true

# The contract of a subclass of ActiveSupport::CurrentAttributes: Rails
# answers each public instance method the subclass defines or mixes in on
# the class, by a def or method_missing that calls the method of the same
# name once on the class's instance and returns what it returns. An
# attribute's reader and writer are left out: attribute writes them, and
# no checked def gives the instance reader a type. README.md beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem types such a class method by the instance method it
# calls, in the rounds that read the app's own methods. It loads no gem of
# the application; current_attributes_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class CurrentAttributes < Contract
    about "A subclass of ActiveSupport::CurrentAttributes answers each public instance method that it defines or " \
      "mixes in on the class: the class method calls the method of the same name once on the class's instance, with the " \
      "same arguments and block, and returns what it returns. An attribute's reader and writer are not part of it."
    after "delegations"

    stands_on "activesupport",
      "lib/active_support/current_attributes.rb" => [
        "ActiveSupport::CurrentAttributes::<<self#instance: current_instances[current_instances_key] ||= new",
        "ActiveSupport::CurrentAttributes::<<self#method_added: Delegation.generate(singleton_class, [name], to: :instance, as: self, nilable: false)",
        "ActiveSupport::CurrentAttributes::<<self#method_missing: instance.public_send(name, ...)"
      ],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    at_run_time "the class's instance", free: "the instance is an object of the class the call is made on, made with new, and " \
      "the gem types the class method by that class's own instance method of the name"
    # It calls class methods of each kind on a subclass of its own.
    observed_by "current_attributes_conformance"
    assumes "no file of the application defines a class method of the same name on the subclass, which Rails would keep"

    BY = %w[
      ActiveSupport::CurrentAttributes::<<self#method_added
      ActiveSupport::CurrentAttributes::<<self#instance
      ActiveSupport::CurrentAttributes::<<self#method_missing
      ActiveSupport::Delegation::<<self#generate
    ].freeze
    forwards BY.first, by: BY

    # What the conformance must see for each kind of class method.
    SAME = {
      "a def" => true, "arguments and a block" => true,
      "a method of an included module" => true, "the instance method is called once" => true,
      "one instance for the class" => true, "a subclass has its own instance" => true
    }.freeze
    SEEN = { "same" => SAME }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end
  end
end

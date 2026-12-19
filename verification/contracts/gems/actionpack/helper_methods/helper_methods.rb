# frozen_string_literal: true

# The contract of a controller's helper methods: `helper_method :name`
# writes a def of the name into the controller's HelperMethods module,
# which passes every argument and the block to the controller's method of
# the name and returns what it returns. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem types such a def by the method it calls, in the
# rounds that read the app's own methods. It loads no gem of the
# application; helper_methods_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class HelperMethods < Contract
    about "A controller's helper method: helper_method writes into the controller's HelperMethods module a def of each name " \
      "that calls the controller's method of the name with the same arguments and block, and returns what it returns."
    after "flash_and_session"

    stands_on "actionpack",
      "lib/abstract_controller/helpers.rb" => [
        "AbstractController::Helpers::ClassMethods#helper_method: _helpers_for_modification.class_eval <<~ruby_eval.lines.map(&:strip).join(\";\"), file, line",
        "AbstractController::Helpers::ClassMethods#_helpers_for_modification: self._helpers = define_helpers_module(self, superclass._helpers)",
        "AbstractController::Helpers::ClassMethods#define_helpers_module: klass.const_set(:HelperMethods, mod)"
      ]
    at_run_time "the view's controller", assumed: "a controller's HelperMethods module is mixed only into the views of that controller " \
      "and its subclasses, so the view's controller is one of them; an app that mixes it into another class reaches another object"
    at_run_time "the name's method on the controller", free: "the def calls the name with send, and the gem types it by the " \
      "controller's own method of the name, with the methods that override it"
    # It calls each kind of helper method through a view of a made-up controller.
    observed_by "helper_methods_conformance"
    assumes "a controller's HelperMethods module is mixed only into the views of that controller and its subclasses",
      "no file of the application defines a method of the same name on the HelperMethods module again"

    BY = %w[
      AbstractController::Helpers::ClassMethods#helper_method
      AbstractController::Helpers::ClassMethods#_helpers_for_modification
      AbstractController::Helpers::ClassMethods#define_helpers_module
    ].freeze
    forwards BY.first, by: BY

    # What the conformance must see: for each kind of call, whether the
    # view's helper gave the very object the controller's method gave.
    SAME = {
      "no argument" => true, "positional and keyword arguments" => true, "a block" => true, "a private method" => true,
      "an override in a subclass" => true
    }.freeze
    SEEN = { "same" => SAME }.freeze

# Lean holds what the conformance saw to the model: for each kind of
# call the view's helper gave the very object the controller's method
# gave. The rows are the keys of SAME, so a row the conformance did
# not hand over stops here.
def self.certify(lean, report, _signatures)
  same = report.fetch("observations").fetch("same")
  lean.decide "agrees", lean.list(SAME.keys.map { same.fetch(_1) == true ? "true" : "false" }),
    about: "For each kind of call, the view's helper gave the very object the controller's method gave."
end

def self.write(page)
      page.observed(**SEEN)
    end
  end
end

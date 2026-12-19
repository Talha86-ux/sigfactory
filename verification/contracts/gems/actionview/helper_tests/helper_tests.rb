# frozen_string_literal: true

# The contract of the helper a test of Action View tests: a direct
# subclass of ActionView::TestCase includes, when Ruby makes its first
# instance, the helper module that `tests` names, or else the module
# its own name leads to. README.md beside this file says what it stands
# on.
#
# Boundary: this file reads what the conformance saw. It writes no
# signature: the gem reads such a test with the helper's methods.
# helper_tests_conformance.rb loads Action View, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class HelperTests < Contract
    about "The helper a test of Action View tests: a direct subclass of ActionView::TestCase includes the module " \
      "that `tests` names, else the first module that its own name leads to with Test taken off, when it makes an instance."

    TEST_CASE = "ActionView::TestCase"
    LOOKUP = "ActionView::TestCase::Behavior::ClassMethods"

    stands_on "actionview",
      "lib/action_view/test_case.rb" => [
        "ActionView::TestCase::Behavior::ClassMethods#tests: self.helper_class = helper_class",
        "ActionView::TestCase::Behavior::ClassMethods#determine_default_helper_class: Module === constant && !(Class === constant)",
        "ActionView::TestCase::Behavior::ClassMethods#helper_class: @helper_class ||= determine_default_helper_class(name)",
        "ActionView::TestCase::Behavior::ClassMethods#new: include_helper_modules!",
        "ActionView::TestCase::Behavior::ClassMethods#include_helper_modules!: helper(helper_class) if helper_class",
        "ActionView::TestCase::Behavior::ClassMethods#include_helper_modules!: include _helpers"
      ]
    stands_on "actionpack",
      "lib/abstract_controller/helpers.rb" => [
        "AbstractController::Helpers::Resolution#modules_for_helpers: module_or_helper_prefix",
        "AbstractController::Helpers::ClassMethods#helper: _helpers_for_modification.include(mod)"
      ]
    stands_on "activesupport",
      "lib/active_support/testing/constant_lookup.rb" => [
        'ActiveSupport::Testing::ConstantLookup::ClassMethods#determine_constant_from_test_name: names.last.sub!(/Test$/, "")',
        "ActiveSupport::Testing::ConstantLookup::ClassMethods#determine_constant_from_test_name: break(constant) if yield(constant)",
        "ActiveSupport::Testing::ConstantLookup::ClassMethods#determine_constant_from_test_name: names.pop"
      ]
    at_run_time "the constants the test's name leads to", free: "the gem picks the module from the classes and modules the app's code and signatures define, as Ruby would find them"
    at_run_time "the module `tests` names", free: "the gem reads the constant written in the test's body"
    # It makes tests of each kind from a test case of its own, in a child
    # Ruby on the locked archives.
    observed_by "helper_tests_conformance", on: :archives
    assumes "the test does not set helper_class itself, and calls `tests` with a constant written in its body or not at all",
      "no file of the application defines the methods below again"

    BY = ["#{LOOKUP}#tests", "#{LOOKUP}#determine_default_helper_class", "#{LOOKUP}#helper_class", "#{LOOKUP}#new",
          "#{LOOKUP}#include_helper_modules!", "AbstractController::Helpers::Resolution#modules_for_helpers",
          "AbstractController::Helpers::ClassMethods#helper",
          "ActiveSupport::Testing::ConstantLookup::ClassMethods#determine_constant_from_test_name"].freeze
    helper_tests TEST_CASE, by: BY

    # What the conformance must see: for each test it makes, the helper
    # module its instance includes, or nil for none.
    INCLUDED = {
      "ShelfHelperTest" => "ShelfHelper",
      "PricesTest" => "ShelfHelper",
      "Admin::OrdersHelperTest" => "Admin",
      "CartTest" => nil
    }.freeze
    SEEN = { "included" => INCLUDED }.freeze

    def self.write(page)
      page.observed(**SEEN)
    end

    # HelperTests.lean holds the module each test of the conformance
    # included to the module the model's lookup gives for its name.
    def self.certify(lean, report, _signatures)
      included = report.fetch("observations").fetch("included")
      parts = ->(name) { lean.list(name.split("::").map { lean.string(_1) }) }
      rows = INCLUDED.keys.map do |name|
        helper = included.fetch(name)
        lean.tuple(parts.(name), helper.nil? ? "none" : "(some #{parts.(helper)})")
      end
      lean.decide "agrees", lean.list(rows), about: "Each test included the helper module its name or its tests call leads to."
    end
  end
end

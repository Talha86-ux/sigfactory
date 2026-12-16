# frozen_string_literal: true

# Makes tests of Action View from a test case of its own and hands the
# contract the helper module that an instance of each includes.
#
# It runs on the archives: the form installs the locked actionview and
# actionpack, and the locked dependencies of both, for a child Ruby, and
# holds the files to the plan's digests.

require_relative "../../../conformance"
require_relative "helper_tests"

Contracts::Conformance.run("helper_tests", on: :archives, dependencies_of: %w[actionview actionpack]) do |check|
  require "active_support/all"
  require "action_view"
  require "action_view/test_case"

  # The helpers and the constants a test's name can lead to.
  Object.const_set(:ShelfHelper, Module.new { def shelf_label = "shelf" })
  Object.const_set(:Admin, Module.new)
  Object.const_set(:Cart, Class.new)
  helpers = { "ShelfHelper" => ShelfHelper, "Admin" => Admin }
  tests = {
    "ShelfHelperTest" => Class.new(ActionView::TestCase),
    "PricesTest" => Class.new(ActionView::TestCase) { tests ShelfHelper },
    "Admin::OrdersHelperTest" => Class.new(ActionView::TestCase),
    "CartTest" => Class.new(ActionView::TestCase)
  }
  tests.each do |name, test|
    *outer, own = name.split("::")
    (outer.empty? ? Object : Object.const_get(outer.join("::"))).const_set(own, test)
  end

  included = check.observing do
    tests.to_h do |name, test|
      instance = test.new("test_it")
      [name, helpers.find { |_, helper| instance.is_a?(helper) }&.first]
    end
  end
  check.holds("a test answers the methods of the helper it includes") do
    tests.fetch("ShelfHelperTest").new("test_it").shelf_label == "shelf"
  end
  check.saw(included:)
end

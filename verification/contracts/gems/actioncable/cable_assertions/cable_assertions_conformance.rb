# frozen_string_literal: true

# Runs the broadcast assertions of the locked Action Cable on its test
# adapter, in a test case of ActionCable::TestCase, with the locked
# Minitest. It checks that each assertion runs the method of the locked
# ActionCable::TestHelper, and hands the contract the counts and the
# outcome of each case (broadcasts.rb).
#
# It runs on the archives: the form installs the locked actioncable and
# minitest, and the locked dependencies of actioncable, for a child Ruby,
# and holds the loaded files to the plan's digests.

require_relative "../../../conformance"

Contracts::Conformance.run("cable_assertions", on: :archives, dependencies_of: %w[actioncable]) do |check|
  require "active_support/all"
  require "action_cable"
  require "action_cable/subscription_adapter/test"
  require "action_cable/test_helper"
  require "action_cable/test_case"
  require_relative "broadcasts"

  helper = File.join(Gem.loaded_specs.fetch("actioncable").full_gem_path, "lib/action_cable/test_helper.rb")
  check.holds("each broadcast assertion of ActionCable::TestCase runs the locked ActionCable::TestHelper") do
    %i[assert_broadcasts assert_no_broadcasts assert_broadcast_on].all? do |name|
      method = ActionCable::TestCase.instance_method(name)
      method.owner == ActionCable::TestHelper && method.source_location&.first == helper
    end
  end
  check.saw(cases: check.observing { CableBroadcasts.rows(ActionCable::TestCase) })
end

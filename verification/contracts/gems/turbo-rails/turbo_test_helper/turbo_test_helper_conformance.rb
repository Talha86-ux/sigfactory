# frozen_string_literal: true

# Shows that a test case which includes Turbo::Broadcastable::TestHelper
# gets the broadcast assertions of the locked ActionCable::TestHelper, and
# that they give the same cases as in ActionCable::TestCase
# (../../actioncable/cable_assertions/broadcasts.rb).
#
# It loads Turbo's stream name module and test helper from the installed
# turbo-rails into stand-in Turbo and Turbo::Streams modules, and never
# requires turbo-rails, which needs a booted application.
#
# It runs on the archives: the form installs the locked turbo-rails and
# actioncable, and the locked dependencies of both, for a child Ruby, and
# holds the files to the plan's digests.

require_relative "../../../conformance"

Contracts::Conformance.run("turbo_test_helper", on: :archives, dependencies_of: %w[actioncable turbo-rails]) do |check|
  require "active_support/all"
  require "action_cable"
  require "action_cable/subscription_adapter/test"
  require "action_cable/test_helper"
  require_relative "../../actioncable/cable_assertions/broadcasts"

  turbo = Gem.loaded_specs.fetch("turbo-rails").full_gem_path
  Object.const_set(:Turbo, Module.new)
  Turbo.const_set(:Streams, Module.new)
  load File.join(turbo, "app/channels/turbo/streams/stream_name.rb")
  load File.join(turbo, "lib/turbo/broadcastable/test_helper.rb")
  receiver = Class.new(ActiveSupport::TestCase) { include Turbo::Broadcastable::TestHelper }
  check.holds("a test case that includes Turbo's helper gets the assertions of ActionCable::TestHelper") do
    %i[assert_broadcasts assert_no_broadcasts assert_broadcast_on].all? { receiver.instance_method(_1).owner == ActionCable::TestHelper }
  end
  check.saw(cases: check.observing { CableBroadcasts.rows(receiver) })
end

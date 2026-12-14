# frozen_string_literal: true

# The contract of Turbo's test helper: where turbo-rails is locked, its
# engine makes every ActiveSupport::TestCase include
# Turbo::Broadcastable::TestHelper, which includes ActionCable::TestHelper,
# so every test case has the broadcast assertions. README.md beside this
# file says what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# turbo_test_helper_conformance.rb does, in a child Ruby.

require_relative "../../../contract"
require_relative "../../actioncable/cable_assertions/cable_assertions"

module Contracts
  class TurboTestHelper < Contract
    about "Turbo's engine makes ActiveSupport::TestCase include the broadcast assertions of ActionCable::TestHelper."
    # It adds a mixin of the module that the cable assertions write.
    after "cable_assertions"

    ENGINE = "lib/turbo/engine.rb"
    # The conformance runs the assertions of the locked Action Cable and
    # Minitest through Turbo's helper, so those are installed too. They come
    # first: the child takes the gems in this order, and Turbo would take
    # other ones than the locked ones before them.
    stands_on "minitest", "lib/minitest/assertions.rb" => ["def assert_equal exp, act, msg = nil"]
    stands_on "actioncable", "lib/action_cable/test_helper.rb" => ["def assert_broadcasts(stream, number, &block)"]
    stands_on "turbo-rails",
      "lib/turbo/engine.rb" => ["include Turbo::Broadcastable::TestHelper", "if defined?(ActiveJob)"],
      "lib/turbo/broadcastable/test_helper.rb" => ["include ActionCable::TestHelper", "include Turbo::Streams::StreamName"],
      "app/channels/turbo/streams/stream_name.rb" => ["module Turbo::Streams::StreamName"]
    at_run_time "defined?(ActiveJob)",
      assumed: "the engine runs the include only where Active Job is loaded, which a Rails test suite does; the conformance boots no application to see the engine run it"
    # It runs the cases of the cable assertions on a test case that
    # includes Turbo's helper, in a child Ruby on the locked archives.
    observed_by "turbo_test_helper_conformance", on: :archives
    assumes "the test suite loads Active Job, as Rails does, so the engine runs the include"

    # The one engine file that was read. The markers do not say yet when
    # the include runs, so another engine file stops the contract.
    ENGINE_SHA256 = "bf181d9d3e1d69aeff2acdbfc0fa001187f542e33c118ff7fec9d4e830519909"

    def self.write(page)
      page.stop("the cable assertions were not written") unless page.wrote("cable_assertions")
      page.stop("another Turbo engine file than the one that was read") unless page.sources.dig(ENGINE, :sha256) == ENGINE_SHA256
      page.observed(cases: CableAssertions::CASES)
      page.add(<<~RBS)
        class ::ActiveSupport::TestCase
          include ::ActionCable::TestHelper
        end
      RBS
    end

    def self.examples(probe, _report)
      probe.inherits "::ActiveSupport::TestCase"
      probe.accepts 'assert_broadcasts("probe", 2)', as: "true"
      probe.accepts 'assert_no_broadcasts("probe") { :ignored }', as: "true"
      probe.accepts 'assert_broadcast_on("probe", { message: "ok" })', as: "true"
      probe.refuses 'assert_broadcasts("probe", "two")', because: "Ruby::ArgumentTypeMismatch"
      probe.refuses 'assert_no_broadcasts("probe")', as: "::Integer"
    end
  end
end

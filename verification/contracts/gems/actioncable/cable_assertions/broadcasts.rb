# frozen_string_literal: true

# The ten cases that the cable assertion conformances run on a test case
# class: each calls one assertion of ActionCable::TestHelper on the test
# adapter, and notes the counts the assertion compares and what it gave.
# The turbo_test_helper conformance runs the same cases on a test case
# that gets the assertions from Turbo, so the two must agree.
#
# Boundary: it runs in the child Ruby of a conformance, where the locked
# Action Cable is loaded, and writes nothing but broadcasts on the test
# adapter.

module CableBroadcasts
  STREAM = "sigfactory-probe"
  OTHER = "sigfactory-other"

  # The rows by case name. A count row holds the count the assertion
  # expects, the stream's messages before and after the call (before is 0
  # with no block, where the assertion counts every message), and what the
  # assertion gave. A payload row holds the messages that carry the data.
  def self.rows(klass)
    server = ActionCable.server
    server.config.logger = Logger.new(nil)
    server.config.cable = { "adapter" => "test" }
    test = klass.new("sigfactory_cable_assertion_probe")
    test.before_setup
    send = ->(stream, value) { server.broadcast(stream, { value: }) }
    rows = {}
    rows["empty"] = count(test, 0) { test.assert_no_broadcasts(STREAM) }
    send.(STREAM, 1)
    rows["total"] = count(test, 1) { test.assert_broadcasts(STREAM, 1) }
    rows["delta"] = count(test, 2, block: true) do
      test.assert_broadcasts(STREAM, 2) do
        send.(STREAM, 2)
        send.(STREAM, 3)
        :ignored
      end
    end
    rows["unrelated"] = count(test, 0, block: true) { test.assert_no_broadcasts(STREAM) { send.(OTHER, 4) } }
    rows["restored"] = count(test, 3) { test.assert_broadcasts(STREAM, 3) }
    rows["payload"] = payload(test, 1) { test.assert_broadcast_on(STREAM, { value: 1 }) }
    rows["block_payload"] = payload(test, 4, block: true) { test.assert_broadcast_on(STREAM, { value: 4 }) { send.(STREAM, 4) } }
    rows["wrong_total"] = count(test, 1) { test.assert_broadcasts(STREAM, 1) }
    rows["wrong_delta"] = count(test, 0, block: true) { test.assert_no_broadcasts(STREAM) { send.(STREAM, 5) } }
    rows["wrong_payload"] = payload(test, 9) { test.assert_broadcast_on(STREAM, { value: 9 }) }
    rows
  ensure
    test&.after_teardown
  end

  def self.count(test, expected, block: false, &call)
    before = block ? test.broadcasts(STREAM).size : 0
    gave = outcome(&call)
    { "expected" => expected, "before" => before, "after" => test.broadcasts(STREAM).size, "gave" => gave }
  end

  def self.payload(test, value, block: false, &call)
    before = test.broadcasts(STREAM).size
    gave = outcome(&call)
    data = ActiveSupport::JSON.decode(ActiveSupport::JSON.encode({ value: }))
    messages = test.broadcasts(STREAM)[(block ? before : 0)..]
    { "matching" => messages.count { ActiveSupport::JSON.decode(_1) == data }, "gave" => gave }
  end

  # "passed" when the assertion gave true, "failed" when it raised the
  # failure of a test. Anything else stops the conformance.
  def self.outcome
    value = yield
    raise "A cable assertion gave #{value.inspect}, not true" unless value.equal?(true)
    "passed"
  rescue Minitest::Assertion
    "failed"
  end
end

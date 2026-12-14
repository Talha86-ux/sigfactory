# frozen_string_literal: true

# The contract of the broadcast assertions of Action Cable's test helper:
# assert_broadcasts, assert_no_broadcasts, and assert_broadcast_on give
# true when they pass, and ActionCable::TestCase includes them. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# cable_assertions_conformance.rb does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class CableAssertions < Contract
    about "The broadcast assertions of Action Cable's test helper, and ActionCable::TestCase that includes them."
    after "assertion_calls"

    # Minitest first: the child takes the gems in this order, and Action
    # Cable would take another Minitest than the locked one before it.
    stands_on "minitest", "lib/minitest/assertions.rb" => ["def assert_equal exp, act, msg = nil"]
    stands_on "actioncable",
      "lib/action_cable/test_helper.rb" => ["def assert_broadcasts(stream, number, &block)", "actual_count = new_messages.size",
        "actual_count = broadcasts(stream).size", "assert_broadcasts stream, 0, &block",
        "def assert_broadcast_on(stream, data, &block)", "assert message, error_message",
        "(old_messages + new_messages).each { |m| pubsub_adapter.broadcast(stream, m) }"],
      "lib/action_cable/subscription_adapter/test.rb" => ["class Test < Async", "broadcasts(channel) << payload", "channels_data[channel] ||= []"],
      "lib/action_cable/test_case.rb" => ["class TestCase < ActiveSupport::TestCase", "include ActionCable::TestHelper"]
    at_run_time "ActionCable.server.pubsub",
      free: "before_setup of the helper puts a new test adapter in its place for each test, and after_teardown puts the old one back, so the assertions count on the test adapter whatever the application configures"
    # It broadcasts on the test adapter in a child Ruby on the locked Action Cable.
    observed_by "cable_assertions_conformance", on: :archives

    # The cases the signatures are written for, as broadcasts.rb notes
    # them: a count row holds the count the assertion expects and the
    # stream's messages before and after the call, a payload row the
    # messages that carry the data, and each what the assertion gave.
    CASES = {
      "empty" => { "expected" => 0, "before" => 0, "after" => 0, "gave" => "passed" },
      "total" => { "expected" => 1, "before" => 0, "after" => 1, "gave" => "passed" },
      "delta" => { "expected" => 2, "before" => 1, "after" => 3, "gave" => "passed" },
      "unrelated" => { "expected" => 0, "before" => 3, "after" => 3, "gave" => "passed" },
      "restored" => { "expected" => 3, "before" => 0, "after" => 3, "gave" => "passed" },
      "payload" => { "matching" => 1, "gave" => "passed" },
      "block_payload" => { "matching" => 1, "gave" => "passed" },
      "wrong_total" => { "expected" => 1, "before" => 0, "after" => 4, "gave" => "failed" },
      "wrong_delta" => { "expected" => 0, "before" => 4, "after" => 5, "gave" => "failed" },
      "wrong_payload" => { "matching" => 0, "gave" => "failed" }
    }.freeze
    ASSERTIONS = %i[assert_broadcasts assert_no_broadcasts assert_broadcast_on].freeze

    def self.write(page)
      page.observed(cases: CASES)
      page.add(<<~RBS)
        module ::ActionCable
        end
        module ::ActionCable::TestHelper
          def assert_broadcasts: (::String, ::Integer) ?{ () -> void } -> true
          def assert_no_broadcasts: (::String) ?{ () -> void } -> true
          def assert_broadcast_on: (::String, top) ?{ () -> void } -> true
        end
        class ::ActionCable::TestCase < ::ActiveSupport::TestCase
          include ::ActionCable::TestHelper
        end
      RBS
    end

    def self.examples(probe, _report)
      probe.inherits "::ActionCable::TestCase"
      probe.accepts 'assert_broadcasts("probe", 2)', as: "true"
      probe.accepts 'assert_no_broadcasts("probe") { :ignored }', as: "true"
      probe.accepts 'assert_broadcast_on("probe", { message: "ok" })', as: "true"
      probe.refuses 'assert_broadcasts("probe", "two")', because: "Ruby::ArgumentTypeMismatch"
      probe.refuses 'assert_no_broadcasts("probe")', as: "::Integer"
    end

    def self.certify(lean, report, signatures)
      report.fetch("observations").fetch("cases").each do |name, row|
        lean.decide "checkRow", row(lean, row), about: "What the case #{name} counted and what its assertion gave."
      end
      ASSERTIONS.each do |name|
        methods = signatures.methods("ActionCable::TestHelper", name)
        raise "#{name} is not written once with one overload" unless methods.one? && methods.first.overloads.one?
        block = methods.first.overloads.first.method_type.block
        returns = signatures.returns("ActionCable::TestHelper", name)
        lean.decide "checkWritten", lean.word(returns), lean.tag(block.nil? ? "none" : block.required ? "required" : "optional"),
          about: "What #{name} gives back as written, and whether its block may be left out."
      end
    end

    def self.row(lean, row)
      gave = lean.tag(row.fetch("gave"))
      if row.key?("matching")
        "(.payload #{row.fetch('matching')} #{gave})"
      else
        "(.count #{row.values_at('expected', 'before', 'after').join(' ')} #{gave})"
      end
    end
  end
end

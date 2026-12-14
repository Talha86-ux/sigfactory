# frozen_string_literal: true

# Holds the certificate of the transaction contract to what it is for:
# Lean accepts what the conformance sees on Active Record, and refuses a
# case that returned another value, a handle whose closed? gives a value
# the written RBS leaves out, and a handle that is open after it closed.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "transaction"

class TransactionCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CASES = Contracts::Transaction::CASES
  HANDLES = Contracts::Transaction::HANDLES
  STATES = "nil | true | :committed | :fully_committed | :rolledback | :fully_rolledback | :invalidated"

  def signatures(states)
    <<~RBS
      class ::ActiveRecord::Transaction
        def open?: () -> bool
        def closed?: () -> (#{states})
      end
    RBS
  end

  def accepted(cases: CASES, handles: HANDLES, states: STATES)
    certified("transaction", report: { observations: { cases:, handles: } }, signatures: signatures(states))
  end

  def test_what_active_record_gives_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_rollback_that_returns_a_value_is_refused
    taken, printed = accepted(cases: CASES.merge("rolled_back" => ["value", false]))
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_joined_rollback_that_drops_the_write_is_refused
    refute accepted(cases: CASES.merge("joined_rollback" => ["nilValue", false])).first
  end

  def test_a_state_the_written_rbs_leaves_out_is_refused
    refute accepted(states: STATES.sub(" | :fully_rolledback", "")).first
  end

  def test_a_closed_that_is_only_a_bool_is_refused
    refute accepted(states: "true").first
  end

  def test_a_handle_open_after_it_closed_is_refused
    refute accepted(handles: HANDLES.merge("after" => [true, "fully_committed"])).first
  end
end

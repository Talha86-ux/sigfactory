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

  def test_what_active_record_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a rollback that returns a value" => { cases: CASES.merge("rolled_back" => ["value", false]) },
      "a joined rollback that drops the write" => { cases: CASES.merge("joined_rollback" => ["nilValue", false]) },
      "a state the written rbs leaves out" => { states: STATES.sub(" | :fully_rolledback", "") },
      "a closed that is only a bool" => { states: "true" },
      "a handle open after it closed" => { handles: HANDLES.merge("after" => [true, "fully_committed"]) }
    ) { |**changed| accepted(**changed) }
  end
end

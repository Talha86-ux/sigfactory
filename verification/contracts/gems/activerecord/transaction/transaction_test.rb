# frozen_string_literal: true

# What the contract reads from the locked bodies, on made-up sources, and
# that it writes nothing when no conformance ran or when its conformance
# found other files loaded than the ones it stands on.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "transaction"

class TransactionTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"

  MANAGER = <<~RUBY
    module ActiveRecord
      class TransactionState
        def initialize(state = nil)
          @state = state
        end

        def finalized? = @state

        def commit! = @state = :committed
        def full_rollback! = @state = :fully_rolledback
        def nullify! = @state = nil
      end

      class Transaction
        def initialize = @state = TransactionState.new
        def closed? = @state.finalized?
      end
    end
  RUBY

  HANDLE = <<~RUBY
    module ActiveRecord
      class Transaction
        def closed?
          @internal_transaction.nil? || @internal_transaction.closed?
        end
      end
    end
  RUBY

  def states(source) = Contracts::Transaction.manager_states(Prism.parse(source).value)

  def test_the_states_are_each_value_written_to_the_state
    assert_equal ["nil", ":committed", ":fully_rolledback"], states(MANAGER)
  end

  def test_a_state_the_model_does_not_name_is_not_read
    assert_nil states(MANAGER.sub(":committed", ":stamped"))
  end

  def test_a_state_given_to_the_constructor_is_not_read
    assert_nil states(MANAGER.sub("TransactionState.new", "TransactionState.new(:committed)"))
  end

  def test_a_closed_that_reads_more_than_the_state_is_not_read
    assert_nil states(MANAGER.sub("def closed? = @state.finalized?", "def closed? = @state.finalized? || @parcel"))
  end

  def test_the_handle_defers_to_the_internal_transaction
    assert Contracts::Transaction.handle_defers?(Prism.parse(HANDLE).value)
    refute Contracts::Transaction.handle_defers?(Prism.parse(HANDLE.sub(" || ", " && ")).value)
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("transaction", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/active_record/transaction.rb of activerecord-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("transaction", text: BEFORE, observations: { unresolved: reason })
  end
end

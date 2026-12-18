# frozen_string_literal: true

# The contract of Active Record transactions: `transaction` on a model
# class and on a record gives the block's value or nil, and the handle the
# block gets answers `open?` with a bool and `closed?` with one of the
# values the locked bodies can return. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# transaction_conformance.rb does.

require "prism"
require_relative "../../../contract"

module Contracts
  class Transaction < Contract
    about "Active Record transactions: transaction gives the block's value or nil, and the handle's closed? gives nil, true, or a state."
    after "core_ext"

    stands_on "activerecord",
      "lib/active_record/transactions.rb" => ["def transaction(**options, &block)", "connection.transaction(**options, &block)",
        "self.class.transaction(**options, &block)"],
      "lib/active_record/connection_adapters/abstract/database_statements.rb" => ["def transaction(requires_new: nil, isolation: nil, joinable: true, &block)",
        "if !requires_new && current_transaction.joinable?", "yield current_transaction.user_transaction",
        "within_new_transaction(isolation: isolation, joinable: joinable, &block)", "rescue ActiveRecord::Rollback"]
    # The values closed? can return are read from the locked bodies, not
    # from a reviewed digest of each file, so a version that moves other
    # code in these files keeps the contract. Each file gives its part:
    # the handle gives true when it has no internal transaction, and the
    # internal transaction gives each state it can hold.
    stands_on "activerecord", "lib/active_record/connection_adapters/abstract/transaction.rb" => ["yield transaction.user_transaction", "rollback_transaction", "commit_transaction"] do |source|
      states = manager_states(Prism.parse(source).value)
      { closed_states: states } if states
    end
    stands_on "activerecord", "lib/active_record/transaction.rb" => ["def open?", "!closed?", "def closed?", "@internal_transaction.nil? || @internal_transaction.closed?"] do |source|
      { closed_states: ["true"] } if handle_defers?(Prism.parse(source).value)
    end
    derives "the values ActiveRecord::Transaction#closed? returns, read from the locked TransactionState"
    at_run_time "ActiveRecord.default_transaction_isolation_level",
      free: "the level changes when a transaction raises, not what it returns; the contract types the block's value"
    # It runs each case of the model and each handle on the bundle's own Active Record.
    observed_by "transaction_conformance"

    # The types the gem ships, which the pipeline writes too. A model's
    # transaction hands the options and the block to the connection's,
    # which gives the block's value, or nil when the block raises
    # ActiveRecord::Rollback; a record's calls its class's.
    TRANSACTION_TYPE = "[A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?"
    BY = ["ActiveRecord::Transactions::ClassMethods#transaction", "ActiveRecord::ConnectionAdapters::DatabaseStatements#transaction",
          "ActiveRecord::ConnectionAdapters::TransactionManager#within_new_transaction"].freeze
    gives "ActiveRecord::Transactions::ClassMethods#transaction", TRANSACTION_TYPE, by: BY
    gives "ActiveRecord::Transactions#transaction", TRANSACTION_TYPE, by: ["ActiveRecord::Transactions#transaction", *BY]

    CASES = {
      "committed" => ["value", true], "false_value" => ["falseValue", true],
      "rolled_back" => ["nilValue", false], "raised" => ["exception", false],
      "joined_rollback" => ["nilValue", true], "savepoint_rollback" => ["nilValue", false]
    }.freeze
    HANDLES = { "before" => [true, nil], "after" => [false, "fully_committed"],
      "nonjoinable" => [false, true], "rolled_back" => [false, "fully_rolledback"],
      "savepoint" => [false, "rolledback"] }.freeze
    # Each value closed? can return, as RBS writes it, and the name the
    # Lean model gives it. The order is the order of the written union.
    CLOSED_RESULTS = {
      "nil" => "nilValue", "true" => "trueValue", ":committed" => "committed", ":fully_committed" => "fullyCommitted",
      ":rolledback" => "rolledBack", ":fully_rolledback" => "fullyRolledBack", ":invalidated" => "invalidated"
    }.freeze

    def self.write(page)
      page.observed(cases: CASES, handles: HANDLES)
      states = page.sources.values.flat_map { _1.fetch(:closed_states, []) }.uniq
      page.add(<<~RBS)
        class ::ActiveRecord::Transaction
          def open?: () -> bool
          def closed?: () -> (#{(CLOSED_RESULTS.keys & states).join(" | ")})
        end
        class ::ActiveRecord::Base
          def self.transaction: [A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?
          def transaction: [A] (?requires_new: bool?, ?joinable: bool) { (::ActiveRecord::Transaction) -> A } -> A?
        end
      RBS
    end

    def self.examples(probe, _report)
      probe.accepts 'model.transaction { "done" }', model: "singleton(::ActiveRecord::Base)", as: "::String?"
      probe.accepts "record.transaction(requires_new: true) { |handle| handle.open? }", record: "::ActiveRecord::Base", as: "bool | nil"
      probe.refuses 'record.transaction { "done" }', record: "::ActiveRecord::Base", as: "::String"
      probe.refuses "record.transaction", record: "::ActiveRecord::Base", because: "Ruby::RequiredBlockMissing"
      probe.refuses 'record.transaction(joinable: "no") { 1 }', record: "::ActiveRecord::Base", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "handle.closed?", handle: "::ActiveRecord::Transaction", as: "bool"
    end

    def self.certify(lean, report, signatures)
      seen = report.fetch("observations")
      rows = CASES.keys.map do |name|
        result, persists = seen.fetch("cases").fetch(name)
        lean.tuple(lean.tag(name), lean.tag(result), persists)
      end
      lean.decide "List.all", lean.list(rows), "checkCase", about: "What each case of the conformance returned, and whether its write stayed."
      closed = signatures.methods("ActiveRecord::Transaction", :closed?).last.overloads.first.method_type.type.return_type
      states = (closed.respond_to?(:types) ? closed.types : [closed]).map { CLOSED_RESULTS.fetch(_1.to_s) }
      handles = seen.fetch("handles").values.map do |opened, state|
        lean.tuple(lean.tag(CLOSED_RESULTS.fetch(state.is_a?(String) ? ":#{state}" : state.inspect)), opened)
      end
      lean.decide "checkHandles", lean.tags(states), lean.list(handles),
        about: "Each handle the conformance saw is open only before it closed, and its closed? is a value the written RBS names."
    end

    class << self
      # Whether ActiveRecord::Transaction#closed? is true with no internal
      # transaction, and the internal transaction's closed? otherwise.
      def handle_defers?(tree)
        only(body_of(tree, "Transaction", :closed?))&.slice == "@internal_transaction.nil? || @internal_transaction.closed?"
      end

      # What the internal transaction's closed? can return: its
      # TransactionState's finalized?, which is the state itself. The state
      # is each value TransactionState writes to @state: a Symbol, nil, or
      # the argument of initialize, whose default is nil while every
      # TransactionState.new in the file passes none. Nil when a body has
      # another shape, or a value is one the Lean model does not name.
      def manager_states(tree)
        return unless only(body_of(tree, "Transaction", :closed?))&.slice == "@state.finalized?"
        finalized = only(body_of(tree, "TransactionState", :finalized?))
        return unless finalized.is_a?(Prism::InstanceVariableReadNode) && finalized.name == :@state
        state = tree.breadth_first_search { _1.is_a?(Prism::ClassNode) && _1.constant_path.slice == "TransactionState" }
        default = body_of(tree, "TransactionState", :initialize)&.parameters&.optionals&.find { _1.name == :state }
        constructions = []
        tree.breadth_first_search do |node|
          constructions << node if node.is_a?(Prism::CallNode) && node.name == :new && node.receiver&.slice == "TransactionState"
          false
        end
        writes = []
        state.breadth_first_search { writes << _1 if _1.is_a?(Prism::InstanceVariableWriteNode) && _1.name == :@state; false }
        values = writes.map do |write|
          case write.value
          when Prism::SymbolNode then ":#{write.value.unescaped}"
          when Prism::NilNode then "nil"
          when Prism::LocalVariableReadNode
            next "nil" if write.value.name == :state && default&.value.is_a?(Prism::NilNode) && constructions.all? { _1.arguments.nil? }
          end
        end
        return if values.include?(nil)
        values.uniq if (values - CLOSED_RESULTS.keys).empty?
      end

      private

      def body_of(tree, klass, name)
        owner = tree.breadth_first_search { _1.is_a?(Prism::ClassNode) && _1.constant_path.slice == klass }
        owner&.body&.body&.find { _1.is_a?(Prism::DefNode) && _1.name == name && !_1.receiver }
      end

      def only(definition) = definition&.body&.body&.one? && definition.body.body.first
    end
  end
end

# frozen_string_literal: true

# Runs transactions on the bundle's own Active Record, in a database in
# memory of its own, and hands the contract what it saw: what each case
# returned and whether its write stayed, and what each handle answered to
# open? and closed?. It loads Active Record alone, and no application.

require_relative "../../../conformance"

Contracts::Conformance.run("transaction", application: false, plan: :required) do |check|
  require "active_record"

  record = Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_transaction_records"
    def self.name = "TransactionRecord"
  end
  record.establish_connection(adapter: "sqlite3", database: ":memory:")
  record.with_connection do |connection|
    root = Gem.loaded_specs.fetch("activerecord").full_gem_path
    forward = "lib/active_record/transactions.rb"
    active = {
      record.method(:transaction) => forward, record.instance_method(:transaction) => forward,
      connection.method(:transaction) => "lib/active_record/connection_adapters/abstract/database_statements.rb",
      connection.transaction_manager.method(:within_new_transaction) => "lib/active_record/connection_adapters/abstract/transaction.rb",
      ActiveRecord::Transaction.instance_method(:closed?) => "lib/active_record/transaction.rb"
    }
    check.holds("each method the contract reads is the one of the locked file") do
      active.all? { |method, path| method.source_location&.first == File.join(root, path) }
    end
    connection.create_table(record.table_name) { _1.string :label, null: false }
  end

  result = lambda do |value|
    case value
    when :done then "value"
    when false then "falseValue"
    when nil then "nilValue"
    else raise "Unexpected transaction return value"
    end
  end
  measure = ->(label, value) { [result.(value), record.exists?(label:)] }

  cases = {}
  handles = {}
  current = nil
  check.observing do
    committed = record.transaction do |handle|
      check.holds("the block gets an ActiveRecord::Transaction") { handle.instance_of?(ActiveRecord::Transaction) }
      handles[:before] = [handle.open?, handle.closed?]
      current = handle
      record.create!(label: "committed")
      :done
    end
    handles[:after] = [current.open?, current.closed?]
    cases[:committed] = measure.("committed", committed)
    false_value = record.new.transaction(joinable: false) do |handle|
      handles[:nonjoinable] = [handle.open?, handle.closed?]
      record.create!(label: "false_value")
      false
    end
    cases[:false_value] = measure.("false_value", false_value)
    rolled_back = record.new.transaction do |handle|
      current = handle
      record.create!(label: "rolled_back")
      raise ActiveRecord::Rollback
    end
    handles[:rolled_back] = [current.open?, current.closed?]
    cases[:rolled_back] = measure.("rolled_back", rolled_back)
    marker = RuntimeError.new("transaction probe")
    begin
      record.transaction do
        record.create!(label: "raised")
        raise marker
      end
    rescue RuntimeError => error
      raise unless error.equal?(marker)
      cases[:raised] = ["exception", record.exists?(label: "raised")]
    end
    record.transaction do |outer|
      [false, true].each do |requires_new|
        label = requires_new ? "savepoint_rollback" : "joined_rollback"
        inner = record.transaction(requires_new:) do |handle|
          check.holds("a nested block gets a new handle only with requires_new") { handle.equal?(outer) != requires_new }
          current = handle
          record.create!(label:)
          raise ActiveRecord::Rollback
        end
        handles[:savepoint] = [current.open?, current.closed?] if requires_new
        cases[label.to_sym] = [result.(inner)]
      end
    end
  end
  %w[joined_rollback savepoint_rollback].each do |label|
    cases.fetch(label.to_sym) << record.exists?(label:)
  end

  check.saw(cases:, handles:)
end

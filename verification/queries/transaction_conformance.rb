# frozen_string_literal: true

# Check adapter behavior using a disposable in-memory database.
require "active_record"
require "digest"
require "json"

module TransactionConformance
  class Record < ActiveRecord::Base
    self.table_name = "sigfactory_transaction_records"
  end

  def self.run(plan)
    return plan if plan["unresolved"]
    gem = Gem.loaded_specs.fetch("activerecord")
    matched = plan.fetch("sources").all? do |path, row|
      gem.full_name == row.fetch("gem") &&
        Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    return { unresolved: "loaded transaction sources differ from locked archives" } unless matched

    Record.establish_connection(adapter: "sqlite3", database: ":memory:")
    Record.with_connection do |connection|
      verify_dispatch(connection, gem.full_gem_path)
      connection.create_table(Record.table_name) { _1.string :label, null: false }
      cases, handles = cases()
      plan.merge(cases:, handles:)
    end
  end

  def self.verify_dispatch(connection, root)
    forward = "lib/active_record/transactions.rb"
    methods = {
      Record.method(:transaction) => forward, Record.instance_method(:transaction) => forward,
      connection.method(:transaction) => "lib/active_record/connection_adapters/abstract/database_statements.rb",
      connection.transaction_manager.method(:within_new_transaction) => "lib/active_record/connection_adapters/abstract/transaction.rb",
      ActiveRecord::Transaction.instance_method(:closed?) => "lib/active_record/transaction.rb"
    }
    raise "Unexpected transaction dispatch" unless methods.all? { |method, path| method.source_location&.first == File.join(root, path) }
  end

  def self.cases
    rows = {}
    handles = {}
    current = nil
    committed = Record.transaction do |handle|
      raise "Unexpected transaction handle" unless handle.instance_of?(ActiveRecord::Transaction)
      handles[:before] = [handle.open?, handle.closed?]
      current = handle
      Record.create!(label: "committed")
      :done
    end
    handles[:after] = [current.open?, current.closed?]
    rows[:committed] = measure("committed", committed)
    false_value = Record.new.transaction(joinable: false) do |handle|
      handles[:nonjoinable] = [handle.open?, handle.closed?]
      Record.create!(label: "false_value")
      false
    end
    rows[:false_value] = measure("false_value", false_value)
    rolled_back = Record.new.transaction do |handle|
      current = handle
      Record.create!(label: "rolled_back")
      raise ActiveRecord::Rollback
    end
    handles[:rolled_back] = [current.open?, current.closed?]
    rows[:rolled_back] = measure("rolled_back", rolled_back)
    marker = RuntimeError.new("transaction probe")
    begin
      Record.transaction do
        Record.create!(label: "raised")
        raise marker
      end
    rescue RuntimeError => error
      raise unless error.equal?(marker)
      rows[:raised] = ["exception", Record.exists?(label: "raised")]
    end
    Record.transaction do |outer|
      [false, true].each do |requires_new|
        label = requires_new ? "savepoint_rollback" : "joined_rollback"
        inner = Record.transaction(requires_new:) do |handle|
          raise "Wrong nested transaction handle" if handle.equal?(outer) == requires_new
          current = handle
          Record.create!(label:)
          raise ActiveRecord::Rollback
        end
        handles[:savepoint] = [current.open?, current.closed?] if requires_new
        rows[label.to_sym] = [result(inner)]
      end
    end
    %w[joined_rollback savepoint_rollback].each do |label|
      rows.fetch(label.to_sym) << Record.exists?(label:)
    end
    [rows, handles]
  end

  def self.measure(label, value)
    [result(value), Record.exists?(label:)]
  end

  def self.result(value)
    case value
    when :done then "value"
    when false then "falseValue"
    when nil then "nilValue"
    else raise "Unexpected transaction return value"
    end
  end
end

puts JSON.pretty_generate(TransactionConformance.run(JSON.parse(File.binread(ARGV.fetch(0))))) if $PROGRAM_NAME == __FILE__

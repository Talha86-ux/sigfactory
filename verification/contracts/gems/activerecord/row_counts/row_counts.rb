# frozen_string_literal: true

# The contract of the statements that change rows without loading them:
# update_all on a model's relation, its collection, and its own object,
# and delete_all on its relation and its own object, give the count of
# rows the statement changed, an Integer. The count is the adapter's, so
# the type stands only where every database configuration names
# SQLite3's adapter and the adapter answers each method on the way with
# Active Record's own def (the values of "sqlite_models"). README.md
# beside this file says what it stands on.
#
# A collection's delete_all is its own method, which gives the records
# it removed or a count by the association's dependent option, so it is
# left out.
#
# Boundary: this file names the methods and their bodies, and nothing of
# the application. It loads no gem; row_counts_conformance.rb runs the
# statements on the bundle's own Active Record and SQLite3.

require_relative "../../../contract"

module Contracts
  class RowCounts < Contract
    about "update_all and delete_all on a model's relation and its own object, and update_all on its collection, give the count of rows the statement changed, an Integer, where every database configuration names SQLite3's adapter."
    after "record_finders"

    stands_on "activerecord",
      "lib/active_record/relation.rb" => [
        "ActiveRecord::Relation#update_all: return 0 if @none",
        "ActiveRecord::Relation#update_all: model.with_connection do |c|",
        "ActiveRecord::Relation#update_all: c.update(stmt, \"\#{model} Update All\").tap { reset }",
        "ActiveRecord::Relation#delete_all: return 0 if @none",
        "ActiveRecord::Relation#delete_all: model.with_connection do |c|",
        "ActiveRecord::Relation#delete_all: c.delete(stmt, \"\#{model} Delete All\").tap { reset }"
      ],
      "lib/active_record/connection_handling.rb" => [
        "ActiveRecord::ConnectionHandling#with_connection: connection_pool.with_connection(prevent_permanent_checkout: prevent_permanent_checkout, &block)"
      ],
      "lib/active_record/connection_adapters/abstract/connection_pool.rb" => [
        "ActiveRecord::ConnectionAdapters::ConnectionPool#with_connection: yield lease.connection",
        "ActiveRecord::ConnectionAdapters::ConnectionPool#with_connection: yield lease.connection = checkout"
      ],
      # The adapter's update and delete are the methods this writes on
      # the abstract adapter, which clear the query cache and call super.
      "lib/active_record/connection_adapters/abstract/query_cache.rb" => [
        "ActiveRecord::ConnectionAdapters::QueryCache::<<self#dirties_query_cache: base.class_eval <<-end_code, __FILE__, __LINE__ + 1",
        "ActiveRecord::ConnectionAdapters::QueryCache::<<self#dirties_query_cache: super"
      ],
      "lib/active_record/connection_adapters/abstract/database_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::DatabaseStatements#update: exec_update(sql, name, binds)",
        "ActiveRecord::ConnectionAdapters::DatabaseStatements#delete: exec_delete(sql, name, binds)",
        "ActiveRecord::ConnectionAdapters::DatabaseStatements#exec_update: affected_rows(internal_execute(sql, name, binds))",
        "ActiveRecord::ConnectionAdapters::DatabaseStatements#exec_delete: affected_rows(internal_execute(sql, name, binds))",
        "ActiveRecord::ConnectionAdapters::DatabaseStatements#internal_execute: raw_execute(sql, name, binds, prepare: prepare, async: async, allow_retry: allow_retry, materialize_transactions: materialize_transactions, &block)",
        "ActiveRecord::ConnectionAdapters::DatabaseStatements#raw_execute: result = perform_query(conn, sql, binds, type_casted_binds, prepare: prepare, notification_payload: notification_payload, batch: batch)"
      ],
      "lib/active_record/connection_adapters/abstract_adapter.rb" => [
        "ActiveRecord::ConnectionAdapters::AbstractAdapter#log: instrumenter.instrument(",
        "ActiveRecord::ConnectionAdapters::AbstractAdapter#with_raw_connection: yield @raw_connection"
      ],
      # internal_execute passes no batch:, so perform_query takes the
      # path that prepares a statement and sets the count.
      "lib/active_record/connection_adapters/sqlite3/database_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements#perform_query: raw_connection.changes",
        "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements#perform_query: ActiveRecord::Result.empty(affected_rows: affected_rows)",
        "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements#perform_query: ActiveRecord::Result.new(stmt.columns, rows, stmt.types.map { |t| type_map.lookup(t) }, affected_rows: affected_rows)",
        "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements#affected_rows: result.affected_rows"
      ],
      "lib/active_record/result.rb" => [
        "ActiveRecord::Result.empty: new(EMPTY_ARRAY, EMPTY_ARRAY, EMPTY_HASH, affected_rows: affected_rows).freeze",
        "ActiveRecord::Result#initialize: @affected_rows = affected_rows"
      ],
      "lib/active_record/scoping/named.rb" => ["ActiveRecord::Scoping::Named::ClassMethods#all: default_scoped(all_queries: all_queries)"]
    # The delegate line of a model's own object is held by its digest in
    # the gem's file, not by a marker: a marker in a class body holds no
    # body.
    stands_on "activerecord", "lib/active_record/querying.rb" => []
    stands_on "activesupport",
      "lib/active_support/notifications/instrumenter.rb" => ["ActiveSupport::Notifications::Instrumenter#instrument: yield payload if block_given?"],
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    at_run_time "@none", free: "a relation made with none gives 0 without a statement, and any other gives the statement's count"
    at_run_time "the database configurations and the adapter a model's connection is of", guarded: "the gem reads every configuration of every environment and each model's own in the booted app, and fills the types only where all of them name SQLite3's adapter class itself, and that class answers each adapter method on the way with the def of the locked files"
    at_run_time "the count SQLite3 reports", free: "perform_query reads raw_connection.changes only after total_changes moved, and 0 otherwise; the sqlite3 gem's changes is sqlite3_changes made an Integer in C, which the conformance sees"
    at_run_time "@lock of the adapter", free: "ThreadMonitor, Monitor, and NullLock synchronize each give the block's value"
    observed_by "row_counts_conformance"
    assumes "SQLite3::Database#changes gives an Integer, as the sqlite3 gem's C code makes it",
      "a model's relation class, its collection class, and its own object answer update_all and delete_all with Active Record's own defs; the gem withholds the type where the app holds another"

    UPDATE = "(untyped) -> ::Integer"
    DELETE = "() -> ::Integer"
    # The parameters of a delegate line's def, as the skeleton writes
    # them: generate writes (...) when it cannot read the target's method.
    SHAPE = "(*untyped, **untyped)"
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate", "ActiveRecord::Scoping::Named::ClassMethods#all"].freeze
    # What each statement goes through after the relation's own def, on
    # the adapter the values name.
    ADAPTER = ["ActiveRecord::ConnectionHandling#with_connection", "ActiveRecord::ConnectionAdapters::ConnectionPool#with_connection",
      "ActiveRecord::ConnectionAdapters::QueryCache::<<self#dirties_query_cache",
      "ActiveRecord::ConnectionAdapters::DatabaseStatements#internal_execute", "ActiveRecord::ConnectionAdapters::DatabaseStatements#raw_execute",
      "ActiveRecord::ConnectionAdapters::AbstractAdapter#log", "ActiveRecord::ConnectionAdapters::AbstractAdapter#with_raw_connection",
      "ActiveSupport::Notifications::Instrumenter#instrument",
      "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements#perform_query",
      "ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements#affected_rows",
      "ActiveRecord::Result.empty", "ActiveRecord::Result#initialize"].freeze
    UPDATE_BY = ["ActiveRecord::Relation#update_all", "ActiveRecord::ConnectionAdapters::DatabaseStatements#update",
      "ActiveRecord::ConnectionAdapters::DatabaseStatements#exec_update", *ADAPTER].freeze
    DELETE_BY = ["ActiveRecord::Relation#delete_all", "ActiveRecord::ConnectionAdapters::DatabaseStatements#delete",
      "ActiveRecord::ConnectionAdapters::DatabaseStatements#exec_delete", *ADAPTER].freeze

    gives "%{model}::ActiveRecord_Relation#update_all", UPDATE, by: UPDATE_BY, expands: "sqlite_models", answered_by: "ActiveRecord::Relation"
    gives "%{model}::ActiveRecord_Associations_CollectionProxy#update_all", UPDATE, by: UPDATE_BY, expands: "sqlite_models",
      answered_by: "ActiveRecord::Relation"
    # The model's own object hands the call to `all`, a relation of the
    # model, with the delegate line of Querying.
    gives "%{model}::<<self#update_all", UPDATE, defined_by: "delegate(*QUERYING_METHODS, to: :all)", shape: SHAPE,
      by: [*DELEGATE, *UPDATE_BY], expands: "sqlite_models", answered_by: "ActiveRecord::Querying"
    gives "%{model}::ActiveRecord_Relation#delete_all", DELETE, by: DELETE_BY, expands: "sqlite_models", answered_by: "ActiveRecord::Relation"
    gives "%{model}::<<self#delete_all", DELETE, defined_by: "delegate(*QUERYING_METHODS, to: :all)", shape: SHAPE,
      by: [*DELEGATE, *DELETE_BY], expands: "sqlite_models", answered_by: "ActiveRecord::Querying"

    # What each statement of the conformance gives, which it compares.
    SEEN = { counts: {
      relation_update: 3, relation_update_sql: 3, relation_update_unchanged: 0, none_update: 0, collection_update: 3, empty_collection_update: 0,
      class_update: 3, none_delete: 0, relation_delete_unchanged: 0, relation_delete: 1, unprepared_update: 2, unprepared_delete: 2, class_delete: 3
    } }.freeze

    def self.write(page)
      page.observed(**SEEN)
      nil
    end

    # Lean runs the conformance's statements on its model of the table and
    # decides the count each gave. A count that is not an Integer is no
    # count of the model.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("counts").map do |name, count|
        raise "#{name} is no statement of the model" unless SEEN.fetch(:counts).key?(name.to_sym)
        raise "#{name} gave #{count.inspect}, which is no count" unless count.is_a?(Integer) && count >= 0
        lean.tuple(lean.tag(name), count)
      end
      lean.decide "agrees", lean.list(seen), about: "Each statement gave the count of rows it changed on the model's table, and 0 for none."
    end

    def self.examples(_probe, _report) = nil
  end
end

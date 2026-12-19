# frozen_string_literal: true

# Runs update_all and delete_all on the bundle's own Active Record and
# SQLite3, on tables of its own in memory: on a relation, a relation made
# with none, a has_many collection (update_all only), and the model's
# class, on rows and on none, with prepared statements and without, and
# hands the contract each count with its class. It also checks that each
# receiver and the connection answer every method on the way with the
# def of the locked files. It runs in the bundle that the conformances
# share, whose application gives Active Record.

require_relative "../../../conformance"

# The collection finds its class by name.
module SigfactoryRowCounts; end

Contracts::Conformance.run("row_counts", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_counted_shelves) { |t| t.string :label }
  check.table(:sigfactory_counted_rows) do |t|
    t.integer :shelf_id
    t.string :label
  end
  row = SigfactoryRowCounts.const_set(:Row, Class.new(ActiveRecord::Base) { self.table_name = "sigfactory_counted_rows" })
  shelf = SigfactoryRowCounts.const_set(:Shelf, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_counted_shelves"
    has_many :rows, class_name: "SigfactoryRowCounts::Row", foreign_key: :shelf_id
  end)

  root = Gem.loaded_specs.fetch("activerecord").full_gem_path
  relation_file = File.join(root, "lib/active_record/relation.rb")
  %i[update_all delete_all].each do |name|
    check.holds("a relation answers #{name} with Relation of the locked file") do
      method = row.all.class.instance_method(name)
      method.owner == ActiveRecord::Relation && method.source_location&.first == relation_file
    end
    check.holds("a model's class answers #{name} with the delegate line of Querying") do
      method = row.singleton_class.instance_method(name)
      method.owner == ActiveRecord::Querying && method.source_location&.first == File.join(root, "lib/active_record/querying.rb")
    end
  end
  check.holds("a collection answers update_all with Relation of the locked file") do
    method = shelf.new.rows.class.instance_method(:update_all)
    method.owner == ActiveRecord::Relation && method.source_location&.first == relation_file
  end
  # Each method a statement goes through on the connection, with the
  # module that answers it and the file of its def.
  statements = "lib/active_record/connection_adapters/abstract/database_statements.rb"
  sqlite = "lib/active_record/connection_adapters/sqlite3/database_statements.rb"
  adapter = "lib/active_record/connection_adapters/abstract_adapter.rb"
  owners = {
    update: ["ActiveRecord::ConnectionAdapters::AbstractAdapter", "lib/active_record/connection_adapters/abstract/query_cache.rb"],
    delete: ["ActiveRecord::ConnectionAdapters::AbstractAdapter", "lib/active_record/connection_adapters/abstract/query_cache.rb"],
    exec_update: ["ActiveRecord::ConnectionAdapters::DatabaseStatements", statements],
    exec_delete: ["ActiveRecord::ConnectionAdapters::DatabaseStatements", statements],
    internal_execute: ["ActiveRecord::ConnectionAdapters::DatabaseStatements", statements],
    raw_execute: ["ActiveRecord::ConnectionAdapters::DatabaseStatements", statements],
    log: ["ActiveRecord::ConnectionAdapters::AbstractAdapter", adapter],
    with_raw_connection: ["ActiveRecord::ConnectionAdapters::AbstractAdapter", adapter],
    perform_query: ["ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements", sqlite],
    affected_rows: ["ActiveRecord::ConnectionAdapters::SQLite3::DatabaseStatements", sqlite]
  }
  row.with_connection do |connection|
    check.holds("the connection is SQLite3's adapter itself") { connection.instance_of?(ActiveRecord::ConnectionAdapters::SQLite3Adapter) }
    owners.each do |name, (owner, file)|
      check.holds("the connection answers #{name} with #{owner} of the locked file") do
        method = connection.class.instance_method(name)
        method.owner.name == owner && method.source_location&.first == File.join(root, file)
      end
    end
  end

  counts = {}
  count = ->(label, value) { counts[label] = [value.class.name, value] }
  check.observing do
    stocked = shelf.create!(label: "stocked")
    bare = shelf.create!(label: "bare")
    3.times { |index| row.create!(shelf_id: stocked.id, label: "row #{index}") }
    count.(:relation_update, row.where(shelf_id: stocked.id).update_all(label: "seen"))
    count.(:relation_update_sql, row.where(shelf_id: stocked.id).update_all("label = 'again'"))
    count.(:relation_update_unchanged, row.where(label: "missing").update_all(label: "seen"))
    count.(:none_update, row.none.update_all(label: "seen"))
    count.(:collection_update, stocked.rows.update_all(label: "shelved"))
    count.(:empty_collection_update, bare.rows.update_all(label: "shelved"))
    count.(:class_update, row.update_all(label: "all"))
    count.(:none_delete, row.none.delete_all)
    count.(:relation_delete_unchanged, row.where(label: "missing").delete_all)
    count.(:relation_delete, row.where(id: row.minimum(:id)).delete_all)
    # Without prepared statements perform_query prepares the statement
    # and closes it, the other way it takes.
    row.with_connection do |connection|
      prepared = connection.prepared_statements
      unprepared = false
      connection.unprepared_statement do
        unprepared = !connection.prepared_statements
        count.(:unprepared_update, row.where(label: "all").update_all(label: "unprepared"))
        count.(:unprepared_delete, row.where(label: "unprepared").delete_all)
      end
      check.holds("the statements ran with prepared statements on and then off") { prepared && unprepared }
    end
    3.times { |index| row.create!(shelf_id: bare.id, label: "row #{index}") }
    count.(:class_delete, row.delete_all)
  end
  check.holds("every count is an Integer") { counts.values.all? { |name, _| name == "Integer" } }
  check.saw(counts: counts.transform_values(&:last))
end

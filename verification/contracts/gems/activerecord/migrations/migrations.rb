# frozen_string_literal: true

# The contract of a migration and of a schema file. A migration answers
# every name it does not define in method_missing, which sends it to the
# execution strategy, and Rails's own strategy sends it to the connection
# of the database being migrated. Current#create_table and #change_table
# yield what that connection's create_table and change_table yield: a
# TableDefinition of its adapter, and a Table. `ActiveRecord::Schema[8.1]`
# is a class of its own under the Compatibility class of that version, and
# its `define` runs its block on a new instance. So the gem declares on
# ActiveRecord::Migration each public method of the connection's adapter,
# types the block of create_table and change_table with the adapter's
# classes, and types the self of `define`, where the booted app settles
# one adapter. README.md beside this file says what it stands on.
#
# Boundary: this file reads what the conformance saw on the shop and the
# adapter the application settles, as the gem reads it
# (pipeline/app_facts.rb), and writes no signature of its own: the gem
# ships the types. It loads no gem; migrations_conformance.rb loads the
# shop's Active Record.

require_relative "../../../contract"

module Contracts
  class Migrations < Contract
    about "A migration and a schema file: the names a migration answers through its connection, the block of create_table and change_table, " \
          "and the self of ActiveRecord::Schema[version].define, where every database configuration names one adapter."

    stands_on "activerecord",
      "lib/active_record/migration.rb" => [
        "ActiveRecord::Migration#method_missing: return super unless execution_strategy.respond_to?(method)",
        # A migration sends the name on by one of two paths, and the lines
        # of a path stand together: to the strategy itself, or through the
        # compatibility behavior the connection picks, whose method_missing
        # comes back to execute_operation.
        [
          [
            "ActiveRecord::Migration#method_missing: execution_strategy.send(method, *arguments, &block)",
            "ActiveRecord::Migration#execution_strategy: @execution_strategy ||= ActiveRecord.migration_strategy.new(self)"
          ],
          [
            "ActiveRecord::Migration#method_missing: compatibility_behavior.public_send(method, *arguments, **kwargs, &block)",
            "ActiveRecord::Migration#compatibility_behavior: connection.compatibility_behavior_for(self.class).new(self)",
            "ActiveRecord::Migration#compatibility_behavior: CompatibilityBehavior.new(self)",
            "ActiveRecord::Migration#execute_operation: execution_strategy.send(method, *arguments, **kwargs, &block)",
            "ActiveRecord::Migration#execution_strategy: @execution_strategy ||= (connection.migration_strategy || ActiveRecord.migration_strategy).new(self)",
            "ActiveRecord::Migration::Current#compatible_table_definition: t.singleton_class.prepend(klass.const_get(:TableDefinition, false))"
          ]
        ],
        "ActiveRecord::Migration#connection: @connection || ActiveRecord::Tasks::DatabaseTasks.migration_connection",
        "ActiveRecord::Migration::Current#create_table: super { |t| yield compatible_table_definition(t) }",
        "ActiveRecord::Migration::Current#change_table: super { |t| yield compatible_table_definition(t) }",
        "ActiveRecord::Migration::Current#compatible_table_definition: t"
      ],
      "lib/active_record/migration/default_strategy.rb" => [
        "ActiveRecord::Migration::DefaultStrategy#method_missing: connection.send(method, ...)",
        "ActiveRecord::Migration::DefaultStrategy#connection: migration.connection"
      ],
      "lib/active_record/migration/compatibility.rb" => [
        "ActiveRecord::Migration::Compatibility::V7_0#create_table: super",
        "ActiveRecord::Migration::Compatibility::V5_0#create_table: super"
      ],
      "lib/active_record/migration/command_recorder.rb" => [
        "ActiveRecord::Migration::CommandRecorder#change_table: yield recorder.delegate.update_table_definition(table_name, recorder)",
        "ActiveRecord::Migration::CommandRecorder#change_table: yield delegate.update_table_definition(table_name, self)"
      ],
      "lib/active_record/connection_adapters/abstract/schema_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::SchemaStatements#create_table: td = build_create_table_definition(table_name, id: id, primary_key: primary_key, force: force, **options, &block)",
        "ActiveRecord::ConnectionAdapters::SchemaStatements#build_create_table_definition: table_definition = create_table_definition(table_name, **options.extract!(*valid_table_definition_options, :_skip_validate_options))",
        "ActiveRecord::ConnectionAdapters::SchemaStatements#build_create_table_definition: yield table_definition if block_given?",
        "ActiveRecord::ConnectionAdapters::SchemaStatements#change_table: yield update_table_definition(table_name, recorder)",
        "ActiveRecord::ConnectionAdapters::SchemaStatements#change_table: yield update_table_definition(table_name, base)",
        "ActiveRecord::ConnectionAdapters::SchemaStatements#update_table_definition: Table.new(table_name, base)",
        "ActiveRecord::ConnectionAdapters::SchemaStatements#create_table_definition: TableDefinition.new(self, name, **options)"
      ],
      "lib/active_record/schema.rb" => [
        "ActiveRecord::Schema.[]: @class_for_version[version] ||= Class.new(Migration::Compatibility.find(version)) do",
        "ActiveRecord::Schema.[]: include Definition",
        "ActiveRecord::Schema::Definition::ClassMethods#define: new.define(info, &block)",
        "ActiveRecord::Schema::Definition#define: instance_eval(&block)"
      ]
    # An app runs the adapter it loads, and Reflect settles that the one
    # it runs makes its tables with one of these, so the others need not
    # load.
    stands_on "activerecord", {
      "lib/active_record/connection_adapters/sqlite3/schema_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::SQLite3::SchemaStatements#create_table_definition: SQLite3::TableDefinition.new(self, name, **options)"
      ],
      "lib/active_record/connection_adapters/postgresql/schema_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaStatements#create_table_definition: PostgreSQL::TableDefinition.new(self, name, **options)",
        "ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaStatements#update_table_definition: PostgreSQL::Table.new(table_name, base)"
      ],
      "lib/active_record/connection_adapters/mysql/schema_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements#create_table_definition: MySQL::TableDefinition.new(self, name, **options)",
        "ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements#update_table_definition: MySQL::Table.new(table_name, base)"
      ]
    }, where_loaded: true
    # Rails 8.1 overrides compatible_table_definition in each version that
    # prepends a module, and has MySQL's own create_table. Rails 8.2 reads
    # the modules in Current#compatible_table_definition and has neither,
    # so a lock holds these lines or does not.
    stands_on "activerecord", {
      "lib/active_record/migration/compatibility.rb" => [
        "ActiveRecord::Migration::Compatibility::V8_0#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V8_0#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V7_0#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V7_0#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V6_1#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V6_1#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V6_0#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V6_0#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V5_2#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V5_2#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V5_0#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V5_0#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V4_2#compatible_table_definition: t.singleton_class.prepend(TableDefinition)",
        "ActiveRecord::Migration::Compatibility::V4_2#compatible_table_definition: super",
        "ActiveRecord::Migration::Compatibility::V5_1#create_table: super(table_name, options: \"ENGINE=InnoDB\", **options)",
        "ActiveRecord::Migration::Compatibility::V5_1#create_table: super"
      ],
      "lib/active_record/connection_adapters/mysql/schema_statements.rb" => [
        "ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements#create_table: super"
      ]
    }, part: :versions
    # The compatibility behavior of Rails 8.2, which no earlier lock has.
    stands_on "activerecord", {
      "lib/active_record/migration/compatibility_behavior.rb" => [
        "ActiveRecord::Migration::CompatibilityBehavior#method_missing: migration.execute_operation(method, ...)"
      ]
    }, part: :behavior
    stands_on "activesupport",
      "lib/active_support/concern.rb" => ["ActiveSupport::Concern#append_features: base.extend const_get(:ClassMethods) if const_defined?(:ClassMethods)"]

    at_run_time "ActiveRecord.migration_strategy", free: "the gem reads it in the booted app, and declares and types nothing unless the strategy it gives is Migration::DefaultStrategy"
    at_run_time "the migration_strategy of the connection's adapter class", free: "the gem reads it in the booted app where the adapter has one, " \
      "and declares and types nothing unless it is nil or Migration::DefaultStrategy"
    at_run_time "the compatibility behavior the connection picks for a migration's class", free: "the gem asks the adapter for it in the booted app " \
      "for Migration::Current and each Compatibility class where the adapter answers compatibility_behavior_for, " \
      "and declares and types nothing unless every answer is Migration::CompatibilityBehavior itself"
    at_run_time "the database configurations and the connection a migration runs on", free: "the gem reads every configuration of every environment in the booted app, " \
      "and declares and types nothing unless they all name one adapter class; the connection of any of them is of that class"
    at_run_time "@connection of a migration", assumed: "it is the connection of the database being migrated, or a CommandRecorder over it while a change is reverted, " \
      "whose change_table yields what the connection makes and whose other statements record the block without calling it"
    observed_by "migrations_conformance"
    assumes "no code of the app defines method_missing, execute_operation, compatible_table_definition, create_table, or change_table " \
            "on a migration ahead of Active Record's, nor method_missing on its compatibility behavior, " \
            "and no code of the app replaces the adapter's create_table_definition or update_table_definition"

    # The statements a migration sends on: each name, any arguments, and
    # what the connection's method returns, which the contract does not
    # read.
    STATEMENT = "(*untyped, **untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped"
    # create_table and change_table yield an object the adapter makes. A
    # Compatibility class prepends a module to its singleton class, which
    # changes how its methods behave and leaves its class as it is.
    CREATE = "(untyped table_name, **untyped) ?{ (::%{definition}) -> untyped } -> untyped"
    CHANGE = "(untyped table_name, **untyped) ?{ (::%{table}) -> untyped } -> untyped"
    # Schema[version] is a class of its own under the Compatibility class
    # of the version, which includes Definition, so it extends Definition's
    # ClassMethods. Its define makes an instance and runs the block on it,
    # which is a Migration::Current, as every Compatibility class is.
    SCHEMA = "(untyped version) -> ::ActiveRecord::Schema::Definition::ClassMethods"
    DEFINE = "(?untyped info) { (::ActiveRecord::Migration::Current) [self: ::ActiveRecord::Migration::Current] -> untyped } -> untyped"

    SENT = %w[
      ActiveRecord::Migration#method_missing ActiveRecord::Migration#execution_strategy ActiveRecord::Migration#connection
      ActiveRecord::Migration#compatibility_behavior ActiveRecord::Migration#execute_operation
      ActiveRecord::Migration::CompatibilityBehavior#method_missing
      ActiveRecord::Migration::DefaultStrategy#method_missing ActiveRecord::Migration::DefaultStrategy#connection
    ].freeze
    COMPATIBLE = %w[V8_0 V7_0 V6_1 V6_0 V5_2 V5_0 V4_2].map { "ActiveRecord::Migration::Compatibility::#{_1}#compatible_table_definition" }.freeze
    CREATED = [
      *SENT, "ActiveRecord::Migration::Current#create_table", "ActiveRecord::Migration::Current#compatible_table_definition", *COMPATIBLE,
      "ActiveRecord::Migration::Compatibility::V7_0#create_table", "ActiveRecord::Migration::Compatibility::V5_1#create_table",
      "ActiveRecord::Migration::Compatibility::V5_0#create_table",
      "ActiveRecord::ConnectionAdapters::SchemaStatements#create_table", "ActiveRecord::ConnectionAdapters::SchemaStatements#build_create_table_definition",
      "ActiveRecord::ConnectionAdapters::SchemaStatements#create_table_definition", "ActiveRecord::ConnectionAdapters::SQLite3::SchemaStatements#create_table_definition",
      "ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaStatements#create_table_definition",
      "ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements#create_table_definition", "ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements#create_table"
    ].freeze
    CHANGED = [
      *SENT, "ActiveRecord::Migration::Current#change_table", "ActiveRecord::Migration::Current#compatible_table_definition", *COMPATIBLE,
      "ActiveRecord::Migration::CommandRecorder#change_table", "ActiveRecord::ConnectionAdapters::SchemaStatements#change_table",
      "ActiveRecord::ConnectionAdapters::SchemaStatements#update_table_definition",
      "ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaStatements#update_table_definition",
      "ActiveRecord::ConnectionAdapters::MySQL::SchemaStatements#update_table_definition"
    ].freeze

    answers "ActiveRecord::Migration#%{statement}", STATEMENT, by: SENT, answered_by: "ActiveRecord::Migration#method_missing", expands: "migration_statements"
    gives "ActiveRecord::Migration::Current#create_table", CREATE, by: CREATED, expands: "migration_tables"
    gives "ActiveRecord::Migration::Current#change_table", CHANGE, by: CHANGED, expands: "migration_tables"
    %w[V7_0 V5_1 V5_0].each do |version|
      gives "ActiveRecord::Migration::Compatibility::#{version}#create_table", CREATE, by: CREATED, expands: "migration_tables"
    end
    gives "ActiveRecord::Schema::<<self#[]", SCHEMA, by: ["ActiveRecord::Schema.[]", "ActiveSupport::Concern#append_features"]
    gives "ActiveRecord::Schema::Definition::ClassMethods#define", DEFINE,
      by: ["ActiveRecord::Schema::Definition::ClassMethods#define", "ActiveRecord::Schema::Definition#define", "ActiveRecord::Schema.[]"]

    # What the conformance must see in the shop alone: the class of what
    # create_table and change_table yield, in a migration of this version
    # and of an old one, where a statement goes, and the self of define.
    SEEN = {
      "tables" => {
        "create_table" => "ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition", "change_table" => "ActiveRecord::ConnectionAdapters::Table",
        "old_create_table" => "ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition", "reverted_change_table" => "ActiveRecord::ConnectionAdapters::Table"
      },
      "statements" => { "defined" => false, "answered" => true, "sent_to" => "ActiveRecord::ConnectionAdapters::SQLite3Adapter" },
      "schema" => { "current" => true, "class_methods" => true, "self_is_argument" => true }
    }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
      page.note(statements: page.app_facts("migration_statements").size, tables: page.app_facts("migration_tables"))
    end

    # Migrations.lean holds what the conformance saw in the shop to the
    # model: the class each block got, where a statement went, and the
    # self of define.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      flag = ->(value) { value == true ? "true" : "false" }
      tables = seen.fetch("tables")
      statements = seen.fetch("statements")
      schema = seen.fetch("schema")
      lean.decide "agrees", lean.list(SEEN.fetch("tables").keys.map { lean.string(tables.fetch(_1).to_s) }),
        flag.(statements.fetch("defined")), flag.(statements.fetch("answered")), lean.string(statements.fetch("sent_to").to_s),
        lean.list(SEEN.fetch("schema").keys.map { flag.(schema.fetch(_1)) }),
        about: "Each block got the adapter's class, a statement went to the connection, and define ran on a Current."
    end

    def self.examples(probe, _report)
      probe.with(ruby: "", rbs: "class MigrationTable\n  def index: (*untyped) -> untyped\nend\nclass MigrationStep\n  def create_table: #{format(CREATE, definition: "MigrationTable")}\n" \
                                "  def define: #{DEFINE.gsub("::ActiveRecord::Migration::Current", "::MigrationStep")}\nend\n")
      probe.accepts "step.create_table(:notes) { |t| t.index(:body) }", step: "::MigrationStep", as: "untyped"
      probe.refuses "step.create_table(:notes) { |t| t.indx(:body) }", step: "::MigrationStep", because: "Ruby::NoMethod"
      probe.accepts "step.define { create_table(:notes) { |t| t.index(:body) } }", step: "::MigrationStep", as: "untyped"
      probe.refuses "step.define { create_tabel(:notes) }", step: "::MigrationStep", because: "Ruby::NoMethod"
    end
  end
end

# Migrations

What a migration and a schema file call: `add_column :users, :name, :string`, `create_table(:users) { |t| t.string :name }`, `ActiveRecord::Schema[8.1].define { ... }`.

## What it writes

- A migration answers a name it does not define through `method_missing`, which sends it to the connection of the database being migrated. So each public method of that connection's adapter is a method of `ActiveRecord::Migration`, untyped: the contract reads where the name goes, not what the adapter's method takes or returns.
- `create_table` gives its block a `TableDefinition` of the adapter, such as `ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition`, in a migration of any version. `change_table` gives its block a `Table` of the adapter.
- `ActiveRecord::Schema[8.1]` is a class whose `define` runs its block on a new instance of it, which is an `ActiveRecord::Migration::Current`, and passes the instance to the block too.

## What the gem ships

The types are the ones the gem ships: `answers` for the names, as a template of the expansion `migration_statements`, and `gives` for `create_table` and `change_table` of `Migration::Current` and of the Compatibility classes that define their own `create_table`, with the classes of the expansion `migration_tables`, and for `Schema.[]` and `define`.
Reflect fills both expansions only where `ActiveRecord.migration_strategy` is `Migration::DefaultStrategy` and every database configuration of every environment names one adapter class. It reads the names from the adapter's public methods that `ActiveRecord::Migration` does not hold, and the classes by calling the adapter's `create_table_definition` and `update_table_definition`, which only build the object, on an adapter that was never connected.
Elsewhere the names are not declared, the blocks stay untyped, and `sigfactory untyped` says why.

## What it stands on

- The marker lines of `stands_on` in the locked Active Record: `Migration#method_missing` sends a name the execution strategy answers to it; the strategy is `ActiveRecord.migration_strategy`, made once per migration; `DefaultStrategy#method_missing` sends the name to `migration.connection`; `Current#create_table` and `#change_table` yield what the connection's methods yield, passed through `compatible_table_definition`, which gives the same object, with a module prepended to its singleton class in a Compatibility class; the connection's `create_table` yields what `create_table_definition` makes, and `change_table` what `update_table_definition` makes, as the adapter's own or the abstract ones; a `CommandRecorder` yields what its connection makes; `Schema.[]` makes a class under the Compatibility class of the version that includes `Definition`, which extends it with `ClassMethods` through `ActiveSupport::Concern`; and `define` runs the block with `instance_eval` on a new instance.
- `migrations_conformance.rb` runs in the shop, on a database in memory, with tables of its own. It runs a migration of this version that creates and changes a table, one of version 5.2 that creates one, and the revert of a change, and notes the class of what each block got. It sees that `ActiveRecord::Migration` holds no `add_column`, answers it, and sends it to the SQLite adapter, and that a schema's `define` runs the block on a `Migration::Current` that is also its argument. The contract writes only when the answers are the ones in `SEEN`.

## What it assumes

- No code of the app defines `method_missing`, `create_table`, or `change_table` on a migration ahead of Active Record's, or replaces the adapter's `create_table_definition` or `update_table_definition`.
- A migration's connection is the connection of the database being migrated, or a `CommandRecorder` over it while a change is reverted.

## What Lean proves

`Migrations.lean` models the bodies the types stand on: `method_missing` sends a name the strategy responds to on to the connection, `create_table` yields `compatible_table_definition` of the adapter's TableDefinition, which prepends modules to its singleton class and keeps its class, `change_table` yields the adapter's Table from the connection or the recorder's delegate, and `define` runs its block on an instance of `Schema[version]`.

- `a_statement_goes_to_the_connection`: for every app, a statement a migration does not define is answered by the connection's method.
- `create_table_yields_the_definition`: the block of `create_table` gets an object of the adapter's TableDefinition, whatever modules the version prepends.
- `change_table_yields_the_table`: the block of `change_table` gets the adapter's Table, reverted or not.
- `define_runs_on_a_current`: the self of `define` is a `Migration::Current`, where every Compatibility class is one.
- `agrees_sound`: the checker that `certify` asks about one run holds what the conformance saw in the shop to the model.

The adapter, its classes, and its public methods are read from the booted app, and the model takes them as given.

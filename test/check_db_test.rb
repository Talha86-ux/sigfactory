# frozen_string_literal: true

require "test_helper"

# The check_db switch of config/sigfactory.rb: the checker reads db/ in
# the target that checks app/, from the Steepfile's text, as check_tests
# does for the tests, and the Steepfile on disk stays as the app wrote it.
class CheckDbTest < Minitest::Test
  STEEPFILE = <<~RUBY
    # frozen_string_literal: true

    target :app do
      signature "sig"
      check "app"
    end
  RUBY

  def test_the_switch_checks_db_in_the_target_that_checks_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      File.write(File.join(dir, "db/seeds.rb"), "Order.where(statsu: \"pending\")\n")

      _, off, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty off.lines.grep(%r{\Adb/}), off

      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_db = true\n", mode: "a")
      _, on, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["db/seeds.rb:1:"], on.lines.grep(%r{\Adb/seeds}).map { _1[/\A[^:]+:\d+:/] }, on
      assert_includes on, "statsu"
      assert_empty on.lines.grep(%r{\Atest/}), "check_db reads no tests"
      assert_equal STEEPFILE, File.read(File.join(dir, "Steepfile"))
      assert Sigfactory::Facts.parse(File.read(File.join(dir, ".sigfactory/facts.json"))).check_db
    end
  end

  # A migration's superclass is a call, `ActiveRecord::Migration[8.1]`,
  # and the booted app says which class it gives, so the migration's
  # defs and the ones it inherits resolve. What the migration answers
  # through method_missing, such as add_column, is the connection's, and
  # the shop's one adapter settles it.
  def test_a_migration_stands_on_the_class_its_version_gives
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      FileUtils.mkdir_p(File.join(dir, "db/migrate"))
      File.write(File.join(dir, "db/migrate/20250101000000_add_notes.rb"), <<~RUBY)
        class AddNotes < ActiveRecord::Migration[8.1]
          def change
            create_table :notes
            say "notes"
            add_column :orders, :note, :string
            Order.find_each { |order| order.statsu }
          end
        end
      RUBY
      File.write(File.join(dir, "db/migrate/20240101000000_add_paid.rb"), "class AddPaid < ActiveRecord::Migration[ 5.2 ]\nend\n")
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_db = true\n", mode: "a")
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")

      assert_equal ["db/migrate/20250101000000_add_notes.rb:6:36: [error] Type `::Order` does not have method `statsu`"],
                   out.lines.grep(%r{\Adb/migrate/}).map { _1.chomp.sub(/(`statsu`).*/, '\1') }
      assert_includes File.read(File.join(dir, "sig/sigfactory/add_notes.rbs")), "class ::AddNotes < ::ActiveRecord::Migration::Current\n"
      assert_includes File.read(File.join(dir, "sig/sigfactory/add_paid.rbs")), "class ::AddPaid < ::ActiveRecord::Migration::Compatibility::V5_2\n"
    end
  end

  MIGRATION = <<~RUBY
    class AddNotes < ActiveRecord::Migration[8.1]
      def change
        create_table :notes do |t|
          t.string :body
          t.strng :title
        end
        change_table :orders do |t|
          t.column :note, :string
          t.colum :other, :string
        end
        add_column :orders, :paid, :boolean
        add_colum :orders, :x, :string
      end
    end
  RUBY

  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.1].define(version: 1) do
      create_table "orders" do |t|
        t.string "status"
        t.strin "x"
      end
      add_index "orders", ["status"]
      add_indx "orders", ["status"]
    end
  RUBY

  # The shop's one adapter settles what a migration sends on and what
  # create_table and change_table yield, and the self of a schema file's
  # define block, so a misspelled statement or column method is refused
  # and the ones the adapter answers pass.
  def test_one_adapter_types_the_statements_the_tables_and_the_schema
    Dir.mktmpdir do |dir|
      migrated(dir)
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")

      assert_equal ["db/migrate/20250101000000_add_notes.rb:5:8: [error] Type `::ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition` does not have method `strng`",
                    "db/migrate/20250101000000_add_notes.rb:9:8: [error] Type `::ActiveRecord::ConnectionAdapters::Table` does not have method `colum`",
                    "db/migrate/20250101000000_add_notes.rb:12:4: [error] Type `::AddNotes` does not have method `add_colum`",
                    "db/schema.rb:4:6: [error] Type `::ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition` does not have method `strin`",
                    "db/schema.rb:7:2: [error] Type `::ActiveRecord::Migration::Current` does not have method `add_indx`"],
                   out.lines.grep(%r{\Adb/}).map { _1.chomp.sub(/(` does not have method `\w+`).*/, '\1') }
    end
  end

  # Where the configurations name two adapters, the app does not settle
  # the connection a migration runs on: nothing a migration sends on is
  # declared, so the checker refuses those calls as it does with no
  # contract, the blocks of create_table and change_table stay untyped,
  # and untyped says why.
  def test_two_adapters_leave_the_statements_and_the_tables_untyped
    Dir.mktmpdir do |dir|
      migrated(dir)
      File.write(File.join(dir, "config/database.yml"), <<~YAML)
        development:
          primary:
            adapter: sqlite3
            database: db/development.sqlite3
          queue:
            adapter: postgresql
            database: queue
      YAML
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = out.lines.grep(%r{\Adb/migrate/}).map { _1[/does not have method `\w+`/] }
      assert_equal ["does not have method `add_colum`", "does not have method `add_column`"], lines.compact.sort, out

      _, untyped, = Shop.sigfactory(dir, "untyped")
      assert_includes untyped, "the booted app does not settle one adapter"
    end
  end

  # A body the contract stands on that another file defines again breaks
  # it: the strategy's connection is no longer the one Active Record
  # wrote, so the blocks stay untyped, the names the adapter answers are
  # declared with no type, as any name a library answers through
  # method_missing is where its premises break, and untyped names the
  # method.
  def test_a_body_defined_again_leaves_the_migration_untyped
    Dir.mktmpdir do |dir|
      migrated(dir)
      File.write(File.join(dir, "config/initializers/strategy.rb"), <<~RUBY)
        ActiveRecord::Migration::DefaultStrategy.class_eval do
          private def connection = migration.connection
        end
      RUBY
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["does not have method `add_colum`"], out.lines.grep(%r{\Adb/migrate/}).map { _1[/does not have method `\w+`/] }, out

      _, untyped, = Shop.sigfactory(dir, "untyped")
      assert_includes untyped, "ActiveRecord::Migration::DefaultStrategy#connection"
    end
  end

  # The schema statements of an adapter the app does not load need not
  # hold, but the ones of the adapter it loads must: where the app's own
  # file defines SQLite's create_table_definition again, the body that
  # runs is not one sigfactory read, so the blocks stay untyped.
  def test_a_loaded_adapter_with_another_body_leaves_the_tables_untyped
    Dir.mktmpdir do |dir|
      migrated(dir)
      File.write(File.join(dir, "config/initializers/adapter.rb"), <<~RUBY)
        ActiveSupport.on_load(:active_record_sqlite3adapter) do
          ActiveRecord::ConnectionAdapters::SQLite3::SchemaStatements.module_eval do
            private def create_table_definition(name, **options) = ActiveRecord::ConnectionAdapters::SQLite3::TableDefinition.new(self, name, **options)
          end
        end
      RUBY
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty out.lines.grep(%r{\Adb/.*TableDefinition}), out

      _, untyped, = Shop.sigfactory(dir, "untyped")
      assert_includes untyped, "ActiveRecord::ConnectionAdapters::SQLite3::SchemaStatements#create_table_definition"
    end
  end

  # A migration runs with its adapter's own strategy where the adapter
  # names one, and sigfactory read only Active Record's: nothing a
  # migration sends on is declared, and the blocks stay untyped.
  def test_an_adapter_with_a_strategy_of_its_own_leaves_the_migration_untyped
    Dir.mktmpdir do |dir|
      migrated(dir)
      File.write(File.join(dir, "config/initializers/strategy.rb"), <<~RUBY)
        ActiveSupport.on_load(:active_record_sqlite3adapter) do
          def self.migration_strategy = ActiveRecord::Migration::ExecutionStrategy
        end
      RUBY
      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      lines = out.lines.grep(%r{\Adb/migrate/}).map { _1[/does not have method `\w+`/] }
      assert_equal ["does not have method `add_colum`", "does not have method `add_column`"], lines.compact.sort, out

      _, untyped, = Shop.sigfactory(dir, "untyped")
      assert_includes untyped, "the booted app does not settle one adapter"
    end
  end

  # With no target that checks app/, nothing reads db/, and untyped says
  # why the switch does nothing.
  def test_no_target_that_checks_app_leaves_db_unread_with_the_reason
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE.sub('check "app"', 'check "lib"'))
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_db = true\n", mode: "a")
      _, out, = Shop.sigfactory(dir, "untyped")
      assert_includes out, "no target of the Steepfile checks app/, so the checker does not read db/ although check_db is on"
      refute_includes out, "does not read the tests"
    end
  end

  private

  def migrated(dir)
    Shop.copy(dir, database: true)
    File.write(File.join(dir, "Steepfile"), STEEPFILE)
    FileUtils.mkdir_p(File.join(dir, "db/migrate"))
    File.write(File.join(dir, "db/migrate/20250101000000_add_notes.rb"), MIGRATION)
    File.write(File.join(dir, "db/schema.rb"), SCHEMA)
    File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_db = true\n", mode: "a")
  end
end

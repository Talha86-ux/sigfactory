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
  # through method_missing, such as add_column, is not declared yet.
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

      assert_equal ["db/migrate/20250101000000_add_notes.rb:5:4: [error] Type `::AddNotes` does not have method `add_column`",
                    "db/migrate/20250101000000_add_notes.rb:6:36: [error] Type `::Order` does not have method `statsu`"],
                   out.lines.grep(%r{\Adb/migrate/}).map { _1.chomp.sub(/(`statsu`).*/, '\1') }
      assert_includes File.read(File.join(dir, "sig/sigfactory/add_notes.rbs")), "class ::AddNotes < ::ActiveRecord::Migration::Current\n"
      assert_includes File.read(File.join(dir, "sig/sigfactory/add_paid.rbs")), "class ::AddPaid < ::ActiveRecord::Migration::Compatibility::V5_2\n"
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
end

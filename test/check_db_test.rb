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

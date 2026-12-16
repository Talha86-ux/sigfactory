# frozen_string_literal: true

require "test_helper"

# The check_scripts switch of config/sigfactory.rb: the checker reads the
# app's other Ruby (config/, the Rake tasks, the Rakefile, and the scripts
# under bin/ and script/) in the target that checks app/, from the
# Steepfile's text, as check_tests does for the tests. A rename then sees
# the calls these files make. The Steepfile on disk stays as the app wrote
# it, and Bundler's and sigfactory's own files stay unread.
class CheckScriptsTest < Minitest::Test
  STEEPFILE = <<~RUBY
    # frozen_string_literal: true

    target :app do
      signature "sig"
      check "app"
    end
  RUBY

  def test_the_switch_checks_the_other_ruby_in_the_target_that_checks_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      FileUtils.mkdir_p(File.join(dir, "lib/tasks"))
      FileUtils.mkdir_p(File.join(dir, "script"))
      File.write(File.join(dir, "lib/tasks/orders.rake"), "Order.where(statsu: \"pending\")\n")
      File.write(File.join(dir, "config/initializers/orders.rb"), "def tidy_orders = Order.where(totl: 1)\n")
      File.write(File.join(dir, "script/tidy"), "#!/usr/bin/env ruby\nOrder.where(placd_at: nil)\n")
      File.write(File.join(dir, "script/notes.txt"), "Order.where(nte: 1)\n")

      _, off, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty off.lines.grep(/statsu|totl|placd_at/), off

      # A rename tool reads them whatever the switch says, with db/ and the
      # tests: the Steepfile `checked` writes names every Ruby file of the
      # app, so a rename sees each call. Bundler's and sigfactory's own
      # files stay out.
      Shop.sigfactory(dir, "checked", File.join(dir, "out"))
      written = File.read(File.join(dir, "out/Steepfile"))
      %w[lib/tasks/orders.rake config/initializers/orders.rb script/tidy Rakefile bin/rails test db].each { assert_includes written, _1.inspect }
      refute_includes written, "\"Gemfile\""
      refute_includes written, "config/sigfactory.rb"
      refute_includes written, "script/notes.txt"

      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_scripts = true\n", mode: "a")
      _, on, = Shop.sigfactory(dir, "check", "--no-baseline")
      found = on.lines.grep(/has no column/).map { _1[/\A[^:]+:\d+/] }
      assert_equal ["config/initializers/orders.rb:1", "lib/tasks/orders.rake:1", "script/tidy:2"], found.sort, on
      assert_empty on.lines.grep(%r{\A(test|db)/}), "check_scripts reads no tests and no db/"
      assert_empty on.lines.grep(%r{\A(Gemfile|config/sigfactory\.rb|script/notes)}), on
      assert_equal STEEPFILE, File.read(File.join(dir, "Steepfile"))
      assert Sigfactory::Facts.parse(File.read(File.join(dir, ".sigfactory/facts.json"))).check_scripts
    end
  end

  # Rake loads a Rake file with `load`, so its top level runs on main,
  # which Rake extends with its DSL, and a def in a namespace's block is
  # the top level's. The checker reads the file so, and still checks the
  # code in the tasks. A file whose first line holds code is read as it
  # is, and untyped says why.
  def test_only_tasks_under_lib_are_added_once
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      config = File.join(dir, "config/sigfactory.rb")
      FileUtils.mkdir_p(File.join(dir, "lib/tasks/shop"))
      File.write(File.join(dir, "lib/tasks/shop/orders.rake"), <<~RUBY)
        # Check the query inside both Rake blocks.
        namespace :shop do
          task orders: :environment do
            Order.where(statsu: "pending")
          end
        end
      RUBY
      %w[Rakefile lib/tasks/helper.rb lib/shop.rake].each do |path|
        File.write(File.join(dir, path), "Order.where(totl: 1)\n", mode: "a")
      end
      _, off, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty off.lines.grep(%r{\A(lib/|Rakefile:)}), off
      File.write(config, "Sigfactory.check_tasks = true\n", mode: "a")
      _, on, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["lib/tasks/shop/orders.rake:4"], on.lines.grep(%r{\A(lib/|Rakefile:)}).map { _1[/\A[^:]+:\d+/] }, on
      File.write(config, "Sigfactory.check_scripts = true\n", mode: "a")
      _, both, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal 1, both.lines.grep(/orders\.rake:4/).size, both
      assert_equal STEEPFILE, File.read(File.join(dir, "Steepfile"))
    end
  end

  def test_a_rake_file_runs_on_main_with_rakes_dsl
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_scripts = true\n", mode: "a")
      FileUtils.mkdir_p(File.join(dir, "lib/tasks"))
      File.write(File.join(dir, "lib/tasks/orders.rake"), <<~RUBY)
        # frozen_string_literal: true

        namespace :orders do
          desc "Tidy the orders"
          task tidy: :environment do
            raise "closed" unless open_for_tidying?
            Order.where(statsu: "pending")
          end

          def open_for_tidying?
            true
          end
        end

        Rake::Task["orders:tidy"].enhance
      RUBY
      File.write(File.join(dir, "lib/tasks/plain.rake"), "Order.where(totl: 1)\n")

      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["lib/tasks/orders.rake:7", "lib/tasks/plain.rake:1"], out.lines.grep(/has no column/).map { _1[/\A[^:]+:\d+/] }.sort, out
      assert_empty out.lines.grep(/lib\/tasks\/orders\.rake/).grep_v(/has no column/), out
      assert_empty out.lines.grep(/\ARakefile/), out
      # A frozen check reads the Rake files the same way.
      _, frozen, = Shop.sigfactory(dir, "check", "--no-baseline", "--frozen")
      assert_equal out.lines.grep(/lib\/tasks/), frozen.lines.grep(/lib\/tasks/), frozen
      facts = Sigfactory::Facts.parse(File.read(File.join(dir, ".sigfactory/facts.json")))
      assert_includes facts.rake_files&.extends, "Rake::DSL"

      _, untyped, = Shop.sigfactory(dir, "untyped")
      assert_includes untyped, "lib/tasks/plain.rake"
    end
  end

  # With no target that checks app/, nothing reads them, and untyped says
  # why the switch does nothing.
  def test_no_target_that_checks_app_leaves_them_unread_with_the_reason
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE.sub('check "app"', 'check "lib"'))
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_scripts = true\n", mode: "a")
      _, out, = Shop.sigfactory(dir, "untyped")
      assert_includes out, "no target of the Steepfile checks app/, so the checker does not read them although check_scripts is on"
      refute_includes out, "does not read the tests"
    end
  end
end

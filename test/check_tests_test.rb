# frozen_string_literal: true

require "test_helper"

# The check_tests switch of config/sigfactory.rb: the checker reads test/
# and spec/ in the target that checks app/, from the Steepfile's text, and
# the Steepfile on disk stays as the app wrote it.
class CheckTestsTest < Minitest::Test
  STEEPFILE = <<~RUBY
    # frozen_string_literal: true

    target :app do
      signature "sig"
      check "app"
    end
  RUBY

  PROBE = <<~RUBY
    # frozen_string_literal: true

    require "test_helper"

    class ProbeTest < ActiveSupport::TestCase
      test "a misspelled column" do
        Order.where(statsu: "pending")
      end
    end
  RUBY

  def test_the_switch_checks_the_tests_in_the_target_that_checks_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      File.write(File.join(dir, "test/models/probe_test.rb"), PROBE)

      _, off, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty off.lines.grep(%r{\Atest/}), off

      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_tests = true\n", mode: "a")
      _, on, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["test/models/probe_test.rb:7:"], on.lines.grep(%r{\Atest/}).map { _1[/\A[^:]+:\d+:/] }, on
      assert_includes on, "statsu"
      status, _, err = Shop.sigfactory(dir, "checked", "--frozen", "tmp/checked")
      assert_equal 0, status, err
      assert_includes File.read(File.join(dir, "tmp/checked/Steepfile")), 'check("test")'
      assert_equal STEEPFILE, File.read(File.join(dir, "Steepfile"))
      assert Sigfactory::Facts.parse(File.read(File.join(dir, ".sigfactory/facts.json"))).check_tests
    end
  end

  # A def at the top of a file the tests load is a private method of
  # Object, so a test that calls it is no check line.
  def test_a_def_at_the_top_of_a_test_file_answers_the_tests
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      File.write(File.join(dir, "test/models/probe_test.rb"), <<~RUBY)
        require "test_helper"

        def pending_order(note)
          Order.new(note: note)
        end

        class ProbeTest < ActiveSupport::TestCase
          test "a helper at the top" do
            pending_order("gift")
            missing_helper
          end
        end
      RUBY
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_tests = true\n", mode: "a")

      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["test/models/probe_test.rb:10:"], out.lines.grep(%r{\Atest/}).map { _1[/\A[^:]+:\d+:/] }, out
      assert_includes out, "missing_helper"
    end
  end

  # A test below ActionView::TestCase calls the helper it tests: Action
  # View includes the module the class name gives, or the one `tests`
  # names, and nothing for a name no module answers.
  def test_a_view_test_calls_the_helper_it_tests
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE)
      FileUtils.mkdir_p(File.join(dir, "test/helpers"))
      File.write(File.join(dir, "test/helpers/money_helper_test.rb"), <<~RUBY)
        require "test_helper"

        class MoneyHelperTest < ActionView::TestCase
          test "by name" do
            amount(5)
          end
        end

        class PricesTest < ActionView::TestCase
          tests MoneyHelper

          test "named by tests" do
            amount(5)
          end
        end

        class ReceiptsTest < ActionView::TestCase
          test "no module of this name" do
            amount(5)
          end
        end
      RUBY
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_tests = true\n", mode: "a")

      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["test/helpers/money_helper_test.rb:19:"], out.lines.grep(%r{\Atest/}).map { _1[/\A[^:]+:\d+:/] }, out
    end
  end

  # With two targets that check app/, the tests could be read with the
  # signatures of either, so neither reads them, and untyped says why.
  def test_no_target_reads_the_tests_when_two_check_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), <<~RUBY)
        target :models do
          signature "sig"
          check "app/models"
        end

        target :rest do
          signature "sig"
          check "app/mailers", "app/services"
        end
      RUBY
      File.write(File.join(dir, "test/models/probe_test.rb"), PROBE)
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_tests = true\n", mode: "a")

      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_empty out.lines.grep(%r{\Atest/}), out
      _, listed, = Shop.sigfactory(dir, "untyped")
      assert_includes listed.lines, "Steepfile test/ and spec/: targets models and rest each check app/, so the checker does not read the tests although check_tests is on\n", listed
    end
  end

  # What a test helper's require mixes into a class that was there before
  # it, as Mocha mixes its stubs into Object, holds in the tests only: the
  # tests get a target of their own that reads it, and app/ still does
  # not. Reflect finds it by requiring the helper's gem; a stand-in for
  # such a gem's facts goes into the facts here, since no gem in the
  # shop's bundle mixes into a class when it is required.
  def test_what_a_test_helper_mixes_in_reaches_the_tests_and_not_the_app
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, "Steepfile"), STEEPFILE.sub('signature "sig"', 'signature "sig"' + "\n" + '  ignore_signature "sig/sigfactory/_tests"'))
      File.write(File.join(dir, "config/sigfactory.rb"), "Sigfactory.check_tests = true\n", mode: "a")
      File.write(File.join(dir, "app/models/stubbed.rb"), "class Stubbed\n  def self.total = Order.new.stubs(:total)\nend\n")
      File.write(File.join(dir, "test/models/stubbed_test.rb"), "class StubbedTest\n  def self.total = Order.new.stubs(:total)\nend\n")
      File.write(File.join(dir, "test/test_helper.rb"), "require \"stubbing\"\n", mode: "a")
      status, _, err = Shop.sigfactory(dir, "facts")
      assert_equal 0, status, err
      facts_path = File.join(dir, ".sigfactory/facts.json")
      facts = JSON.parse(File.read(facts_path))
      stubbing = { "name" => "Stubbing", "kind" => "module", "superclass" => nil, "includes" => [], "extends" => [], "self_type" => "BasicObject", "constants" => [],
                   "defined_methods" => [{ "name" => "stubs", "singleton" => false, "visibility" => "public", "parameters" => [%w[req name]] }],
                   "record" => nil, "url_helpers" => nil, "generated_methods" => [], "mailer_actions" => [], "mailer_prefixes" => [], "prepends" => [], "gem_methods" => [] }
      patch = { "name" => "Object", "kind" => "class", "library" => nil, "includes" => ["Stubbing"], "extends" => [], "prepends" => [], "methods" => [], "library_methods" => [],
                "ruby" => true, "ancestors" => %w[Object Kernel BasicObject], "superclasses" => %w[Object BasicObject], "extended" => %w[Kernel] }
      required = facts["test_libraries"].find { _1["feature"] == "stubbing" }
      required.merge!("gem" => "stubbing", "skipped" => nil, "named" => [{ "library" => "stubbing", "namespace" => stubbing, "app_methods" => [] }], "patches" => [patch])
      File.write(facts_path, JSON.generate(facts))
      # An incomplete namespace would make the next check discard the patch.
      Sigfactory::Facts.parse(File.read(facts_path))

      _, out, = Shop.sigfactory(dir, "check", "--no-baseline")
      assert_equal ["app/models/stubbed.rb:2:"], out.lines.grep(/stubbed/).map { _1[/\A[^:]+:\d+:/] }, out
      assert_includes out, "does not have method `stubs`"
      assert_equal "class ::Object\n  include ::Stubbing\nend\n", File.read(File.join(dir, "sig/sigfactory/_tests/object.rbs")).lines.drop(1).join
      assert_equal STEEPFILE, File.read(File.join(dir, "Steepfile"))
    end
  end
end

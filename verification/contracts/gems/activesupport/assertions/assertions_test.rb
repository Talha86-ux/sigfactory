# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "assertions"

class AssertionsTest < Minitest::Test
  include Contracts::ContractCase

  MINITEST = <<~'R'
    module Minitest
      module Assertions
        def assert test, msg = nil
          true
        end

        def assert_equal exp, act, msg = nil
          assert exp == act, msg
        end

        def refute test, msg = nil
          assert !test, msg
        end

        def refute_nil obj, msg = nil
          refute obj.nil?, msg
        end

        def assert_empty obj, msg = nil
          assert obj.empty?, msg
        end

        def assert_in_delta exp, act, delta = 0.001, msg = nil
          true
        end

        def assert_predicate o1, op, msg = nil
          return true if o1
          assert o1.__send__(op), msg
        end
      end
    end
  R
  TEST = "module Minitest\n  class Test < Runnable\n    include Minitest::Assertions\n  end\nend\n"
  RAILS = <<~'R'
    module ActiveSupport
      module Testing
        module Assertions
          def assert_not object, message = nil
            message ||= "Expected #{object} to be nil or false"
            assert !object, message
          end

          def assert_nothing_raised
            yield
          end
        end
      end
    end
  R
  TEST_CASE = <<~'R'
    module ActiveSupport
      class TestCase < ::Minitest::Test
        extend ActiveSupport::Testing::Declarative
        include ActiveSupport::Testing::Assertions
        prepend ActiveSupport::Testing::SetupAndTeardown
        alias :assert_not_nil :refute_nil
        alias :assert_raise :assert_raises
      end
    end
  R
  # What the conformance sees on the locked gems.
  FACTS = { test_method: true, passed: true, runs_on_test: true, setup_first: true, duplicate_refused: true }.freeze
  INTEGRATION = "module ActionDispatch\n  class IntegrationTest < ActiveSupport::TestCase\n  end\nend\n"
  JOB = "module ActiveJob\n  class TestCase < ActiveSupport::TestCase\n  end\nend\n"
  SYSTEM = "module ActionDispatch\n  class SystemTestCase < ActiveSupport::TestCase\n  end\nend\n"
  APP = {
    "app/models/postal.rb" => "module Postal\nend\n",
    "app/models/parcel.rb" => "class Parcel < ApplicationRecord\nend\n",
    "test/models/parcel_test.rb" => "class ParcelTest < ActiveSupport::TestCase\nend\n",
    "test/jobs/stamp_job_test.rb" => "class StampJobTest < ActiveJob::TestCase\nend\n",
    "test/application_system_test_case.rb" => "class ApplicationSystemTestCase < ActionDispatch::SystemTestCase\nend\n",
    "test/system/parcels_test.rb" => "class ParcelsTest < ApplicationSystemTestCase\nend\n",
    "test/models/postal/label_test.rb" => "class Postal::LabelTest < ActiveSupport::TestCase\nend\n",
    "test/plain_test.rb" => "class PlainTest < Minitest::Test\nend\n"
  }.freeze

  FILES = {
    "minitest" => { "lib/minitest/assertions.rb" => MINITEST, "lib/minitest/test.rb" => TEST },
    "activesupport" => { "lib/active_support/testing/assertions.rb" => RAILS, "lib/active_support/test_case.rb" => TEST_CASE },
    "actionpack" => { "lib/action_dispatch/testing/integration.rb" => INTEGRATION, "lib/action_dispatch/system_test_case.rb" => SYSTEM },
    "activejob" => { "lib/active_job/test_case.rb" => JOB }
  }.freeze
  # What the module that this contract was moved from wrote for APP.
  WRITTEN = <<~RBS
    module ::Minitest
    end
    module ::Minitest::Assertions
      def assert: (top, ?::String?) -> true
      def assert_equal: (top, top, ?::String?) -> true
      def refute: (top, ?::String?) -> true
      def refute_nil: (top, ?::String?) -> true
    end
    class ::Minitest::Runnable
    end
    class ::Minitest::Test < ::Minitest::Runnable
      include ::Minitest::Assertions
    end
    module ::ActiveSupport
    end
    class ::ActiveSupport::TestCase < ::Minitest::Test
      def self.setup: () { () [self: instance] -> void } -> void
      def self.test: (::String) { () [self: instance] -> void } -> void
      def assert_not: (top, ?::String?) -> true
      def assert_not_nil: (top, ?::String?) -> true
    end
    module ::ActionDispatch
    end
    class ::ActionDispatch::IntegrationTest < ::ActiveSupport::TestCase
    end
    module ::ActiveJob
    end
    class ::ActiveJob::TestCase < ::ActiveSupport::TestCase
    end
    module ::ActionDispatch
    end
    class ::ActionDispatch::SystemTestCase < ::ActiveSupport::TestCase
    end
    module ::Postal
    end
    class ::ParcelTest < ::ActiveSupport::TestCase
    end
    class ::StampJobTest < ::ActiveJob::TestCase
    end
    class ::ApplicationSystemTestCase < ::ActionDispatch::SystemTestCase
    end
    class ::Postal::LabelTest < ::ActiveSupport::TestCase
    end
    class ::ParcelsTest < ::ApplicationSystemTestCase
    end
  RBS

  # The evidence of each locked file, with what the contract's block reads
  # from it, as the plan gives it.
  def sources(files = FILES)
    contract = Contracts::Assertions
    blocks = contract.instance_variable_get(:@evidence)
    files.flat_map do |gem, texts|
      texts.map do |path, text|
        [path, { gem: "#{gem}-0.0.0", sha256: Digest::SHA256.hexdigest(text), lines: [] }.merge(blocks.fetch(path).call(text) || {})]
      end
    end.to_h
  end

  # What the conformance saw: each assertion the contract would type gave
  # true, unless `left` names it.
  def returned(left = [])
    found = sources
    mt, rails = Contracts::AssertionTails.typed(found.dig("lib/minitest/assertions.rb", :candidates),
      found.dig("lib/active_support/testing/assertions.rb", :candidates), found.dig("lib/active_support/test_case.rb", :aliases))
    (mt.keys + rails.keys).to_h { [_1.to_s, left.include?(_1) ? "nil" : "true"] }
  end

  def run_on(files: APP, parts: %i[active_job system_test], seen: FACTS.merge(returned: returned))
    written("assertions", files:, sources: sources, parts:, seen:)
  end

  def test_the_test_helpers_get_the_signatures_the_module_wrote
    text, report = run_on
    assert_equal WRITTEN, text
    assert_equal %i[assert assert_equal refute refute_nil], report.fetch(:minitest).keys
    assert_equal "refute_nil", report.fetch(:rails).fetch(:assert_not_nil).fetch(:via)
    assert_equal %w[ParcelTest StampJobTest ApplicationSystemTestCase Postal::LabelTest ParcelsTest], report.fetch(:classes).map { _1[:name] }
    assert_equal ["lib/active_job/test_case.rb", "lib/action_dispatch/system_test_case.rb"], report.fetch(:bases).values.map { _1[:path] }
  end

  def test_an_assertion_the_conformance_did_not_see_give_true_is_left_out
    text, report = run_on(seen: FACTS.merge(returned: returned(%i[refute_nil])))
    refute_includes text, "def refute_nil:"
    # Its alias in Active Support ends in it, so it goes too.
    refute_includes text, "def assert_not_nil:"
    assert_includes text, "def assert_not:"
    assert_equal({ refute_nil: "the conformance did not see it give true", assert_not_nil: "it ends in refute_nil, which is left out" },
      report.fetch(:unobserved))
    assert_equal({}, run_on.last.fetch(:unobserved))
  end

  def test_no_conformance_writes_nothing
    assert_equal ["", { unresolved: "no conformance ran" }], written("assertions", files: APP, sources: sources, parts: %i[active_job system_test])
  end

  def test_a_test_class_on_a_base_that_stands_on_no_file_stops_it
    assert_equal ["", { unresolved: "ActiveJob::TestCase stands on no locked file" }], run_on(parts: %i[system_test])
    # With no test class on it, the base is not needed.
    text, = run_on(files: APP.except("test/jobs/stamp_job_test.rb"), parts: %i[system_test])
    refute_includes text, "ActiveJob"
  end

  def test_an_assertion_with_a_return_is_left_out
    rows = Contracts::AssertionTails.resolve(Contracts::Assertions.candidates(<<~RUBY), {})
      def assert_equal(a, b, msg = nil) = assert(a == b)
      def assert(a, msg = nil) = true
      def refute(a, msg = nil)
        return false if a
        assert(!a)
      end
    RUBY
    assert_equal %i[assert assert_equal], rows.keys
    assert_equal "assert", rows[:assert_equal][:via]
    assert_raises(RuntimeError) { Contracts::Assertions.chain("a", { "a" => { "via" => "a" } }) }
  end

  def test_a_file_that_does_not_say_it_gives_no_evidence
    blocks = Contracts::Assertions.instance_variable_get(:@evidence)
    assert_nil blocks.fetch("lib/active_support/test_case.rb").call(TEST_CASE.sub("include ActiveSupport::Testing::Assertions", ""))
    assert_nil blocks.fetch("lib/active_job/test_case.rb").call(JOB.sub("< ActiveSupport::TestCase", "< Minitest::Test"))
    assert_nil blocks.fetch("lib/minitest/assertions.rb").call("def broken(")
  end

  # The class bodies are read from the tree, so the words must be a
  # statement of the body, and the class the one the contract names.
  def test_each_class_body_reading_holds_only_for_a_statement_of_the_body
    blocks = Contracts::Assertions.instance_variable_get(:@evidence)
    test_case = blocks.fetch("lib/active_support/test_case.rb")
    minitest = blocks.fetch("lib/minitest/test.rb")
    integration = blocks.fetch("lib/action_dispatch/testing/integration.rb")
    nested = "class Minitest::Test < Minitest::Runnable\n  include Minitest::Assertions\nend\n"
    assert_equal({}, minitest.call(nested))
    assert_equal({}, integration.call("class ActionDispatch::IntegrationTest < ::ActiveSupport::TestCase\nend\n"))
    prepend = "    prepend ActiveSupport::Testing::SetupAndTeardown\n"
    {
      "the prepend in a comment" => TEST_CASE.sub(prepend, "    # prepend ActiveSupport::Testing::SetupAndTeardown\n"),
      "the prepend in a method" => TEST_CASE.sub(prepend, "    def self.later\n      prepend ActiveSupport::Testing::SetupAndTeardown\n    end\n"),
      "the prepend under a condition" => TEST_CASE.sub(prepend, "    prepend ActiveSupport::Testing::SetupAndTeardown if ENV[\"SETUP\"]\n"),
      "another superclass" => TEST_CASE.sub("< ::Minitest::Test", "< ::Minitest::Runnable")
    }.each do |miss, text|
      refute_equal TEST_CASE, text, miss
      assert_nil test_case.call(text), miss
    end
    assert_nil minitest.call(TEST.sub("    include Minitest::Assertions\n", "    def setup\n      include Minitest::Assertions\n    end\n"))
    assert_nil minitest.call(TEST.sub("    include", "    # include"))
    assert_nil integration.call(INTEGRATION.sub("< ActiveSupport::TestCase", "< ActionDispatch::Runner"))
    assert_nil integration.call("# class IntegrationTest < ActiveSupport::TestCase\n")
  end

  def test_a_fact_the_conformance_did_not_see_stops_the_run
    error = assert_raises(RuntimeError) { run_on(seen: FACTS.merge(returned: returned, setup_first: false)) }
    assert_match "setup_first", error.message
  end
end

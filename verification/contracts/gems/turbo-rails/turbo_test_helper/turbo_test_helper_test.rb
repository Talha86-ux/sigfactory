# frozen_string_literal: true

# What the Turbo contract writes on a made-up run, and that it writes
# nothing where the cable assertions did not write or when no conformance
# ran. No shop run locks Turbo, so WRITTEN holds the text the contract
# wrote, from an area directory, before it moved here.
#
# Also what the contract reads from the locked files, on made-up files:
# where an engine includes the helper, what a helper includes in the
# class that includes it, and whether the test case runs its load hooks.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "turbo_test_helper"

class TurboTestHelperTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  Reader = Contracts::TurboTestHelper

  BEFORE = "class ::Parcel\nend\n"
  CABLE = { contracts: { cable_assertions: { written: true } } }.freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/turbo/engine.rb" => { gem: "turbo-rails-0.0.0", runs: Reader::RUNS } }.freeze
  SEEN = { cases: Contracts::CableAssertions::CASES }.freeze

  WRITTEN = <<~RBS
    class ::ActiveSupport::TestCase
      include ::ActionCable::TestHelper
    end
  RBS

  def test_what_it_writes_is_the_text_it_wrote_before_it_moved
    text, report = written("turbo_test_helper", text: BEFORE, report: CABLE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE + WRITTEN, text
    assert report[:written]
  end

  def test_no_cable_assertions_leave_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "the cable assertions were not written" }],
      written("turbo_test_helper", text: BEFORE, report: { contracts: {} }, sources: SOURCES, seen: SEEN)
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "the cable assertions were not written" }], written("turbo_test_helper", text: BEFORE)
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("turbo_test_helper", text: BEFORE, report: CABLE, sources: SOURCES)
  end

  # An engine whose initializer holds these statements.
  def engine(statements, before: "")
    <<~RUBY
      module Turbo
        class Engine < Rails::Engine
          config.turbo = ActiveSupport::OrderedOptions.new

          initializer "turbo.stamps" do
            ActiveSupport.on_load(:active_record) { next unless defined?(ActiveJob) }
          end

          initializer "turbo.test_assertions" do
      #{before}
      #{statements}
          end
        end
      end
    RUBY
  end

  INCLUDE = "require \"turbo/broadcastable/test_helper\"\ninclude Turbo::Broadcastable::TestHelper"

  def around(*steps, inner: INCLUDE)
    steps.reverse.reduce(inner) { |text, step| "#{step}#{step.start_with?('if', 'unless') ? '' : ' do'}\n#{text}\nend" }
  end

  def test_the_engine_says_where_it_includes_the_helper
    assert_equal Reader::RUNS,
      Reader.inclusion(engine(around("ActiveSupport.on_load(:action_cable)", "ActiveSupport.on_load(:active_support_test_case)", "if defined?(ActiveJob)")))
    # A block of its own before the include ends alone.
    assert_equal Reader::RUNS,
      Reader.inclusion(engine(around("ActiveSupport.on_load(:action_cable)", "ActiveSupport.on_load(:active_support_test_case)", "if defined?(ActiveJob)"),
        before: "ActiveSupport.on_load(:active_support_test_case) { next if frozen? }"))
  end

  def test_an_engine_with_another_condition_gives_another_list_or_none
    cable, test_case, job = "ActiveSupport.on_load(:action_cable)", "ActiveSupport.on_load(:active_support_test_case)", "if defined?(ActiveJob)"
    assert_equal ["initializer", "on_load(:active_support_test_case)", "if defined?(ActiveJob)"], Reader.inclusion(engine(around(test_case, job)))
    assert_equal Reader::RUNS + ["if defined?(Stamp)"], Reader.inclusion(engine(around(cable, test_case, job, "if defined?(Stamp)")))
    [
      around(cable, test_case, "if defined?(ActiveJob) && Turbo.stamps?"),
      around(cable, test_case, "unless defined?(ActiveJob)"),
      around(cable, test_case, "if defined?(ActiveJob)\nnil\nelse"),
      around(cable, "ActiveSupport.on_load(:active_support_test_case, yield: true)", job),
      around(cable, "Stamps.each", test_case, job),
      around(cable, test_case, job) + "\n" + around(test_case, job),
      around(cable, test_case, job, inner: "return unless Turbo.stamps?\n#{INCLUDE}"),
      around(cable, test_case, inner: "next unless Turbo.stamps?\n" + around(job)),
      around(cable, test_case, job, inner: "def stamp\n#{INCLUDE}\nend"),
      "config.stamps = true"
    ].each { |statements| assert_nil Reader.inclusion(engine(statements)), statements }
    assert_nil Reader.inclusion("module Turbo\n  include Turbo::Broadcastable::TestHelper\nend\n")
    assert_nil Reader.inclusion("module Turbo\n  class Engine < Rails::Engine\n    include Turbo::Broadcastable::TestHelper\n  end\n")
  end

  def test_every_list_of_hooks_and_conditions_reads_back_as_written
    Hegel.test(test_cases: 100, database: nil) do |tc|
      names = tc.draw(arrays(sampled_from(%w[stamp parcel ledger crate]), max_size: 4))
      steps = names.map { tc.draw(booleans) ? ["ActiveSupport.on_load(:#{_1})", "on_load(:#{_1})"] : ["if defined?(#{_1.capitalize})", "if defined?(#{_1.capitalize})"] }
      assert_equal ["initializer", *steps.map(&:last)], Reader.inclusion(engine(around(*steps.map(&:first))))
      at = tc.draw(integers(min_value: 0, max_value: steps.size))
      odd = steps.map(&:first).insert(at, tc.draw(sampled_from(["unless defined?(Stamp)", "Stamps.each", "if Turbo.stamps?", "while Turbo.stamps?"])))
      assert_nil Reader.inclusion(engine(around(*odd)))
    end
  end

  def test_the_helper_says_what_it_includes_in_the_class_that_includes_it
    helper = lambda do |body|
      "module Turbo\n  module Broadcastable\n    module TestHelper\n#{body}\n    end\n  end\nend\n"
    end
    concern = "extend ActiveSupport::Concern\nincluded do\ninclude ActionCable::TestHelper\n\ninclude Turbo::Streams::StreamName\nend\ndef stamp = 1"
    assert_equal %w[ActionCable::TestHelper Turbo::Streams::StreamName], Reader.mixed_in(helper.(concern))
    assert_equal %w[ActionCable::TestHelper Turbo::Streams::StreamName],
      Reader.mixed_in("module Turbo::Broadcastable::TestHelper\n#{concern}\nend\n")
    # With no concern, `included` is not the hook that runs the block on the class.
    assert_nil Reader.mixed_in(helper.(concern.delete_prefix("extend ActiveSupport::Concern\n")))
    assert_nil Reader.mixed_in(helper.("extend ActiveSupport::Concern\ninclude ActionCable::TestHelper"))
    assert_equal [], Reader.mixed_in(helper.("extend ActiveSupport::Concern\nincluded do\nif stamp?\ninclude ActionCable::TestHelper\nend\nend"))
    assert_nil Reader.mixed_in("module Turbo\n  module Stamps\n  end\nend\n")
  end

  def test_the_test_case_says_that_it_runs_its_load_hooks_on_itself
    test_case = lambda do |line|
      "module ActiveSupport\n  class TestCase < ::Minitest::Test\n    #{line}\n  end\nend\n"
    end
    assert Reader.runs_hooks?(test_case.("ActiveSupport.run_load_hooks(:active_support_test_case, self)"))
    refute Reader.runs_hooks?(test_case.("ActiveSupport.run_load_hooks(:active_support_test_case, Stamp)"))
    refute Reader.runs_hooks?(test_case.("ActiveSupport.run_load_hooks(:active_support, self)"))
    refute Reader.runs_hooks?(test_case.("def stamp = ActiveSupport.run_load_hooks(:active_support_test_case, self)"))
    refute Reader.runs_hooks?("ActiveSupport.run_load_hooks(:active_support_test_case, self)\n")
  end
end

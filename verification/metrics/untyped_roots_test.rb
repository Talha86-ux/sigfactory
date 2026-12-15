# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "untyped_roots"

# Each case writes a small app into a run folder's checked folder, lets
# the script run scarp there, and reads where its untyped calls start.
class UntypedRootsTest < Minitest::Test
  STEEPFILE = <<~STEEP
    target :app do
      disable_collection
      signature "sig"
      check "app"
    end
  STEEP

  SIGNATURES = <<~RBS
    class ShelvesController
      def self.before_action: (*Symbol) -> void
      def lookup: (Integer) -> untyped
    end
    class Use
      def self.lookup: () -> untyped
      def run: (untyped) -> untyped
    end
  RBS

  CONTROLLER = <<~RUBY
    class ShelvesController
      before_action :set_shelf

      def show
        @shelf.label
        @count = lookup(1)
        @count.size
        @missing.name
      end

      private

      def set_shelf
        @shelf = lookup(2)
      end
    end
  RUBY

  USE = <<~RUBY
    class Use
      def run(box)
        box.open
        found = Use.lookup
        found.size
        [1].each { |item| item.zero? }
        Use.lookup.each { |row| row.go }
        Use.lookup.map { it.name }
      end
    end
  RUBY

  def setup
    require "scarp"
    skip "scarp has no binary for this platform" unless File.executable?(Scarp.executable)
  rescue LoadError, Scarp::Error
    skip "scarp is not installed"
  end

  def report
    Dir.mktmpdir do |run|
      { "Steepfile" => STEEPFILE, "sig/app.rbs" => SIGNATURES,
        "app/controllers/shelves_controller.rb" => CONTROLLER, "app/use.rb" => USE }.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(run, "checked", path)))
        File.write(File.join(run, "checked", path), text)
      end
      UntypedRoots.report(run, 10)
    end
  end

  def counts(table) = table.transform_values { _1["count"] }

  def test_a_local_is_counted_under_where_it_got_its_value_with_one_place_of_each
    locals = report.fetch(:locals)

    assert_equal({ "parameter" => 1, "call" => 1, "block" => 2 }, counts(locals.fetch(:by_kind)))
    assert_equal({ "Use#run" => { "count" => 1, "example" => "app/use.rb:3" } }, locals.fetch(:parameters))
    assert_equal({ "::Use.lookup" => { "count" => 1, "example" => "app/use.rb:5" } }, locals.fetch(:returned))
    assert_equal({ "each" => { "count" => 1, "receiver" => { "untyped" => { "count" => 1, "example" => "app/use.rb:7" } } },
                   "map" => { "count" => 1, "receiver" => { "untyped" => { "count" => 1, "example" => "app/use.rb:8" } } } },
                 locals.fetch(:blocks))
  end

  def test_a_typed_block_parameter_starts_no_untyped_call
    refute(report.fetch(:locals).fetch(:blocks).values.any? { _1["receiver"].key?("typed") })
  end

  def test_a_controller_ivar_is_counted_under_where_the_controller_wrote_it
    ivars = report.fetch(:ivars)

    assert_equal({ "controller" => 3 }, counts(ivars.fetch(:by_kind)))
    assert_equal({ "before_action" => 1, "same_action" => 1, "nowhere" => 1 }, counts(ivars.fetch(:where)))
    assert_equal({ "untyped, declared so: ::ShelvesController#lookup" => { "count" => 1, "example" => "app/controllers/shelves_controller.rb:5" } },
                 ivars.fetch(:types).fetch(:before_action))
    assert_equal({ "(none)" => 1 }, counts(ivars.fetch(:types).fetch(:nowhere)))
    assert_equal(%w[@count @missing @shelf], ivars.fetch(:names).keys.sort)
  end
end

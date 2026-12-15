# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "parameter_callers"

# Each case writes a small app with the facts `sigfactory facts` would
# give it, lets the script run scarp there, and reads which group each
# method went to and what its callers pass.
class ParameterCallersTest < Minitest::Test
  STEEPFILE = <<~STEEP
    target :app do
      disable_collection
      signature "sig"
      check "app"
    end
  STEEP

  SIGNATURES = <<~RBS
    class Shelf
      def initialize: (untyped name) -> void
      def arrange: () -> untyped
      def label: (untyped text) -> untyped
      def ==: (untyped other) -> bool
      def orphan: (untyped value) -> untyped
      private
      def place: (untyped book, at: untyped) -> untyped
    end
    class Drawer
      def dig: (untyped key) -> untyped
      private
      def hidden: (untyped value) -> untyped
    end
    class Use
      def run: (untyped box) -> untyped
    end
    class ShelvesController
      def show: (?untyped id) -> untyped
    end
  RBS

  SHELF = <<~RUBY
    class Shelf
      def initialize(name)
        @name = name
      end

      def arrange
        place("A book", at: 1)
        place("B book", at: nil)
      end

      def label(text) = text

      def ==(other) = false

      def orphan(value) = value

      private

      def place(book, at:) = [book, at]
    end
  RUBY

  DRAWER = <<~RUBY
    class Drawer
      def dig(key)
        hidden(2)
        send(key)
      end

      private

      def hidden(value) = value
    end
  RUBY

  USE = <<~RUBY
    class Use
      def run(box)
        shelf = Shelf.new("left")
        shelf.label(box)
        shelf.arrange
      end
    end
  RUBY

  CONTROLLER = <<~RUBY
    class ShelvesController
      def show(id = nil) = id
    end
  RUBY

  def namespace(name, methods, superclass: nil)
    { "name" => name, "kind" => "class", "superclass" => superclass, "includes" => [], "extends" => [], "prepends" => [],
      "defined_methods" => methods.map { |method, visibility, parameters| { "name" => method, "singleton" => false, "visibility" => visibility, "parameters" => parameters } },
      "mailer_actions" => [] }
  end

  def facts
    { "namespaces" => [
        namespace("Shelf", [["initialize", "private", [%w[req name]]], ["arrange", "public", []], ["label", "public", [%w[req text]]],
                            ["==", "public", [%w[req other]]], ["orphan", "public", [%w[req value]]],
                            ["place", "private", [%w[req book], %w[keyreq at]]]]),
        namespace("Drawer", [["dig", "public", [%w[req key]]], ["hidden", "private", [%w[req value]]]]),
        namespace("Use", [["run", "public", [%w[req box]]]]),
        namespace("ShelvesController", [["show", "public", [%w[opt id]]]])
      ],
      "controllers" => [{ "name" => "ShelvesController", "actions" => ["show"], "callbacks" => [], "defined" => {} }] }
  end

  def setup
    require "scarp"
    skip "scarp has no binary for this platform" unless File.executable?(Scarp.executable)
  rescue LoadError, Scarp::Error
    skip "scarp is not installed"
  end

  def result
    @result ||= Dir.mktmpdir do |dir|
      app = File.join(dir, "app")
      { "Steepfile" => STEEPFILE, "sig/app.rbs" => SIGNATURES, "app/models/shelf.rb" => SHELF, "app/models/use.rb" => USE, "app/models/drawer.rb" => DRAWER,
        "app/controllers/shelves_controller.rb" => CONTROLLER, ".sigfactory/facts.json" => JSON.generate(facts) }.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(app, path)))
        File.write(File.join(app, path), text)
      end
      calls = ParameterCallers.calls_of(app, File.join(dir, "out"))
      count = ParameterCallers::Count.new(app, calls, facts)
      { rows: count.rows.to_h { [_1[:method].target, _1] }, report: ParameterCallers.report(count, calls, app, nil, top: 10, examples: 5) }
    end
  end

  def group(target) = result[:rows].fetch(target).values_at(:group, :kind)

  def test_each_method_goes_to_the_first_group_that_fits
    assert_equal([4, "action"], group("::ShelvesController#show"))
    assert_equal([4, "overrides a library method"], group("::Shelf#=="))
    assert_equal([3, "initialize from new"], group("::Shelf#initialize"))
    assert_equal([1, "private"], group("::Shelf#place"))
    assert_equal([2, "public"], group("::Shelf#label"))
    assert_equal([5, "never called by name"], group("::Shelf#orphan"))
  end

  def test_a_non_literal_send_in_the_class_leaves_a_private_caller_unseen
    row = result[:rows].fetch("::Drawer#hidden")

    assert_equal([1, "private"], row.values_at(:group, :kind))
    assert_equal(["a non-literal send in the class or its family"], row[:unseen].keys)
  end

  def test_the_values_of_every_seen_call_give_a_union_or_a_root
    seen = result[:report][:seen]

    assert_equal({ methods: 1, parameters: 2, typed: 2, typed_by_size: { "1" => 1, "1 with nil" => 1 }, typed_with_untyped_inside: 0, untyped: 0, untyped_from_parameters: 0, no_call: 0, templates: 0 },
                 seen.fetch("1 private"))
    assert_equal({ "1" => 1 }, seen.fetch("3 initialize from new")[:typed_by_size])
    assert_equal({ "parameter box of Use#run" => { "count" => 1, "example" => "app/models/shelf.rb:11" } }, result[:report][:untyped_roots].fetch("2 public"))
  end
end

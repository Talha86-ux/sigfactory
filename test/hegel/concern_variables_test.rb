# frozen_string_literal: true

# A shop shares a callback across controllers. Change its filters,
# order and writers without changing which def the controller reaches.

require "test_helper"
require "hegel"
require "sigfactory/assigned"
require "sigfactory/results"

class ConcernVariablesTest < Minitest::Test
  include Hegel::Syntax::Methods

  PATH = "app/controllers/packing.rb"
  SOURCE = <<~RUBY
    module Packing
      extend ActiveSupport::Concern
      included do
        before_action :pack
      end
      def pack
        @box = Box.new
      end
      def weigh = @box.weight
    end
    class OrdersController
      include Packing
      def show = @box
      def edit = @box
    end
  RUBY
  TREE = Sigfactory::Receivers.hierarchy(
    parents: { "OrdersController" => "Shop", "Shop" => nil, "Returns" => "OrdersController", "Elsewhere" => nil },
    modules: Set["Packing"], mixins: { "OrdersController" => ["Packing"] }
  )

  def callback(name = "pack", only: nil, except: [], conditional: false)
    Sigfactory::Facts::ActionCallback.new(method: name, only:, except:, conditional:)
  end

  def controller(name = "::OrdersController", callbacks: [callback])
    places = { "pack" => 6, "weigh" => 9 }.transform_values { Sigfactory::Facts::Place.new(path: PATH, line: _1) }
    Sigfactory::Facts::Controller.new(name:, actions: %w[show edit], callbacks:, defined: places)
  end

  def write(owner = "::Packing", type = "::Box")
    Sigfactory::Results::Assignment.new(path: PATH, line: 7, owner:, name: "@box", type:, within: "pack", singleton: false)
  end

  def answers(controllers, writes = [write], source: SOURCE, **options)
    code = Sigfactory::Assigned::Code.new({ PATH => source })
    rows = Sigfactory::Assigned.concerns(code, controllers, TREE)
    Sigfactory::Results.with_concerns([], writes, rows, TREE, [], **options)
  end

  def test_all_ways_in_must_run_the_callback_first
    Hegel.test(test_cases: 50, seed: 24) do |tc|
      only = tc.draw(sampled_from([nil, %w[edit], %w[show edit]]))
      except = tc.draw(sampled_from([[], %w[edit], %w[other]]))
      conditional = tc.draw(sampled_from([false, true]))
      earlier = tc.draw(sampled_from([false, true]))
      hooks = [callback(only:, except:, conditional:)]
      earlier ? hooks.unshift(callback("weigh")) : hooks.push(callback("weigh"))
      expected = !earlier && !conditional && only != %w[edit] && !except.include?("edit")
      row = answers([controller(callbacks: hooks)]).fetch(0)
      assert_equal expected, row.type == "::Box"
      assert_equal expected, row.reason.nil?
    end
  end

  def test_a_skip_override_or_conditional_write_gives_no_guarantee
    skipped = controller("::Returns", callbacks: [])
    assert_empty answers([skipped])
    assert_nil answers([controller, skipped]).first.type
    assert_empty answers([controller.with(defined: {})])
    assert_nil answers([controller], source: SOURCE.sub("Box.new", "Box.new if ready?")).first.type
    assert_nil answers([controller], source: SOURCE.sub("Box.new", "@box || Box.new")).first.type
  end

  def test_an_earlier_callback_can_read_through_a_helper
    source = SOURCE.sub("def weigh = @box.weight", "def weigh = measure\n  def measure = @box.weight")
    host = controller(callbacks: [callback("weigh"), callback])
    host = host.with(defined: host.defined.merge("measure" => Sigfactory::Facts::Place.new(path: PATH, line: 10)))
    assert_nil answers([host], source:).first.type
    assert_nil answers([controller], source: SOURCE.sub("Box.new", "weigh")).first.type
  end

  def test_unseen_writes_prevent_a_type
    assert_match(/attribute writer/, answers([controller], attributes: [["::Returns", "@box"]]).first.reason)
    assert_match(/parcel.rb/, answers([controller], unchecked: { "@box" => "parcel.rb" }).first.reason)
    assert_equal "::Box", answers([controller], attributes: [["::Elsewhere", "@box"]]).first.type
  end

  def test_the_same_receiver_gets_every_writer
    writes = [write, write("::Returns", "::Crate"), write("::Shop", "::Bag"), write("::Elsewhere", "untyped")]
    answer = answers([controller], writes).first
    assert_equal %w[::Bag ::Box ::Crate], answer.type.split(" | ").sort
    assert_match(/untyped/, answers([controller], writes + [write("::Shop", "untyped")]).first.reason)
    assert_match(/no write/, answers([controller], []).first.reason)
    filtered = controller(callbacks: [callback(conditional: true)])
    assert_match(/value written at/, answers([filtered], [write("::Packing", "untyped")]).first.reason)
  end
end

# frozen_string_literal: true

# The shop keeps a union on the class. Only a def whose reads all
# see the same write can use the type of that write.

require "test_helper"
require "hegel"
require "sigfactory/guarded"

class ActionWritesTest < Minitest::Test
  include Hegel::Syntax::Methods
  def test_a_written_intersection_keeps_the_rest_of_the_file_checked
    text = <<~RUBY
      class Parcel
        def pack
          @box = build
          @box.label
        end
        def check
          @box.not_a_method
        end
      end
    RUBY
    signatures = <<~RBS
      class Box
        interface _Unsaved
          def save: () -> bool
        end
        def label: () -> String
      end
      class Parcel
        @box: Box | (Box & Box::_Unsaved) | nil
        def pack: () -> untyped
        def check: () -> untyped
        def build: () -> (Box & Box::_Unsaved)
      end
    RBS
    path = "app/probe.rb"
    write = Sigfactory::Results::Assignment.new(path:, line: 3, owner: "::Parcel", name: "@box",
                                               type: "(::Box & ::Box::_Unsaved)", within: "pack", singleton: false)
    variables = [["::Parcel", "@box", "::Box | (::Box & ::Box::_Unsaved) | nil"]]
    note, = Sigfactory::Guarded.notes({ path => text }, [], variables, writes: [write])
    assert_equal "::Box & ::Box::_Unsaved", note.type
    Probe.project(text, rbs: signatures, facts: Shop.facts, app: {}) do |project|
      project.held_at({ path => { note.line => [note.name, note.type] } })
      assert_equal [[7, "Ruby::NoMethod"]], project.diagnostics.map { |row, _| [row.line, row.id] }
    end
  end


  OWNER = "::OrdersController"
  FILE = "app/controllers/orders_controller.rb"
  TEXT = <<~RUBY
    class OrdersController
      def pack
        @box = build
      end

      def clear
        @box = nil
      end

      def create
        @box.save
      end

      def price
        @rate = "?"
        return if closed?
        @rate = quote
        @rate + 2
      end
    end
  RUBY

  def callback(method, **options)
    Sigfactory::Facts::ActionCallback.new(method:, only: nil, except: [], conditional: false).with(**options)
  end

  def host(callbacks)
    places = { "pack" => 2, "clear" => 6, "create" => 10 }.transform_values { Sigfactory::Facts::Place.new(path: FILE, line: _1) }
    Sigfactory::Facts::Controller.new(name: OWNER, actions: ["create"], callbacks:, defined: places)
  end

  def notes(controllers, text: TEXT, type: "::Box")
    writes = [["pack", "@box", 3, type], ["price", "@rate", 17, "::Float"]].map do |within, name, line, value|
      Sigfactory::Results::Assignment.new(path: FILE, line:, owner: OWNER, name:, type: value, within:, singleton: false)
    end
    variables = [[OWNER, "@box", "::Box | nil"], [OWNER, "@rate", "::String | ::Float"]]
    Sigfactory::Guarded.notes({ FILE => text }, controllers, variables, writes:).to_h { [_1.name, _1.type] }
  end

  def test_a_later_writer_or_a_missing_callback_keeps_the_union
    Hegel.test(test_cases: 80, seed: 35) do |tc|
      before = tc.draw(sampled_from([true, false]))
      only = tc.draw(sampled_from([nil, ["create"], ["show"]]))
      except = tc.draw(sampled_from([[], ["create"], ["show"]]))
      conditional = tc.draw(sampled_from([true, false]))
      chain = [callback("pack", only:, except:, conditional:), callback("clear")]
      chain.reverse! if before
      expected = before && !conditional && only != ["show"] && except != ["create"]
      assert_equal expected, notes([host(chain)])["@box"] == "::Box"
    end
  end

  def test_every_host_and_the_writer_must_agree
    create = host([callback("pack")])
    assert_equal "::Box", notes([create])["@box"]
    refute notes([create, host([]).with(name: "::ReturnsController")]).key?("@box")
    refute notes([create], type: "untyped").key?("@box")
    refute notes([create], text: TEXT.sub("@box.save", "clear\n    @box.save")).key?("@box")
    refute notes([create.with(defined: create.defined.except("pack"))]).key?("@box")
  end

  def test_a_different_write_before_the_last_one_is_fine_only_without_a_read
    assert_equal "::Float", notes([])["@rate"]
    refute notes([], text: TEXT.sub("closed?", "@rate.empty?")).key?("@rate")
    refute notes([], text: TEXT.sub("@rate + 2", "yield\n    @rate + 2")).key?("@rate")
  end
end

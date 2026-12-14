# frozen_string_literal: true

# What the contract types on a made-up bowl class, and the shapes it
# leaves alone: a short exit, an exit of another type, a slot written
# again, a constructor called with an empty array or with two types.

require "minitest/autorun"
require_relative "../../contract_case"

class ObjectsTest < Minitest::Test
  include Contracts::ContractCase

  SOURCE = <<~SOURCE
    class Bowl
      attr_reader :caption
      def initialize(items)
        @caption, @empty = describe(items)
      end
      def empty? = @empty
      private
      def describe(items)
        parts = []
        return ["empty", true] if items.empty?
        parts << "full"
        [parts.join, false]
      end
    end
  SOURCE

  def render(source, calls = 'Bowl.new(["one"])')
    written("objects", files: { "app/models/bowl.rb" => source, "test/bowl.rb" => calls })
  end

  def test_readers_from_all_exits
    signature, report = render(SOURCE)
    assert_equal({ "caption" => "@caption", "empty?" => "@empty" }, report.fetch(:rows).fetch(0)[:readers])
    assert report[:written]
    assert_includes signature, "def initialize: (::Array[::String]) -> void"
    assert_includes signature, "def caption: () -> ::String"
    assert_includes signature, "def empty?: () -> bool"
    assert_includes signature, "def describe: (::Array[::String]) -> [::String, bool]"
  end

  def test_counterexamples
    [
      render(SOURCE.sub('["empty", true]', '["empty"]')),
      render(SOURCE.sub('["empty", true]', '[1, true]')),
      render(SOURCE.sub('parts << "full"', 'parts = nil')),
      render(SOURCE.sub('def empty? = @empty', 'def empty?; @empty = nil; end')),
      render(SOURCE, "Bowl.new([])"),
      render(SOURCE, 'Bowl.new(["one"]); Bowl.new([1])')
    ].each do |signature, report|
      assert_equal ["", { rows: [] }], [signature, report]
    end
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_objects"

class PortableObjectsTest < Minitest::Test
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
    PortableObjects.render({ "app/models/bowl.rb" => source, "test/bowl.rb" => calls }, "")
  end

  def test_readers_from_all_exits
    signature, rows = render(SOURCE)
    assert_equal({ "caption" => "@caption", "empty?" => "@empty" }, rows.fetch(0)[:readers])
    assert_includes signature, "def initialize: (::Array[::String]) -> void"
    assert_includes signature, "def caption: () -> ::String"
    assert_includes signature, "def empty?: () -> bool"
  end

  def test_counterexamples
    assert_empty render(SOURCE.sub('["empty", true]', '["empty"]')).first
    assert_empty render(SOURCE.sub('["empty", true]', '[1, true]')).first
    assert_empty render(SOURCE.sub('parts << "full"', 'parts = nil')).first
    assert_empty render(SOURCE.sub('def empty? = @empty', 'def empty?; @empty = nil; end')).first
    assert_empty render(SOURCE, 'Bowl.new([])').first
    assert_empty render(SOURCE, 'Bowl.new(["one"]); Bowl.new([1])').first
  end
end

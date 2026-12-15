# frozen_string_literal: true

# Check the boundaries shared by contracts on shop text and facts alone.
# No application or checker runs here.

require "minitest/autorun"
require "hegel"
require "json"
require_relative "contracts"
require_relative "unsaved_code"

class ContractPropertiesTest < Minitest::Test
  include Hegel::Syntax::Methods

  Step = Struct.new(:name, :after)

  def test_notes_keep_the_source_lines
    Hegel.test(test_cases: 50, database: nil) do |tc|
      ends = tc.draw(arrays(sampled_from(["\n", "\r\n"]), min_size: 1, max_size: 10))
      ends << ""
      lines = ends.each_index.map { |i| "item = 'café #{i}'" }
      source = lines.zip(ends).map(&:join).join
      notes = lines.each_index.map { |i| { path: "shop.rb", line: i + 1, note: "# item #{i}" } }
      expected = lines.each_index.map { |i| "#{lines[i]} # item #{i}#{ends[i]}" }.join
      [notes, notes.reverse].each do |order|
        assert_equal expected, Contracts.annotated({ "shop.rb" => source.dup }, order).fetch("shop.rb")
      end
    end
  end

  def test_selection_keeps_the_order_of_dependencies
    Hegel.test(test_cases: 50, database: nil) do |tc|
      seeds = tc.draw(arrays(integers(min_value: 0, max_value: 99), min_size: 1, max_size: 15))
      steps = seeds.each_with_index.map do |seed, i|
        parent = seed % (i + 1)
        Step.new("step#{i}", parent == i ? "base" : "step#{parent}")
      end
      order = Contracts.ordered(steps, ["base"]).fetch("base")
      assert_equal steps.sort_by(&:name), order.sort_by(&:name)
      seen = ["base"]
      order.each do |step|
        assert_includes seen, step.after
        seen << step.name
      end
      chosen = steps.select.with_index { |_, i| seeds[i].odd? }
      assert_equal order & chosen, Contracts.ordered(chosen.reverse, ["base"], among: steps.reverse).fetch("base")
    end
  end

  def test_only_one_return_is_read
    Hegel.test(test_cases: 50, database: nil) do |tc|
      counts = tc.draw(arrays(integers(min_value: 1, max_value: 3), max_size: 3))
      declarations = counts.map { |n| "def price: " + Array.new(n, "() -> ::Integer").join(" | ") }
      written = Contracts::Written.new(["class ::Item", "def self.price: () -> ::String", *declarations, "end"].join("\n"))
      type = written.returns("Item", :price, kind: :instance)
      counts == [1] ? assert_equal("::Integer", type) : assert_nil(type)
    end
  end

  def test_lean_quotes_keep_every_printable_character
    # Printable ASCII needs only the two escapes that Lean and JSON share.
    Hegel.test(test_cases: 50, database: nil) do |tc|
      text = tc.draw(arrays(integers(min_value: 32, max_value: 126), max_size: 40)).pack("C*")
      text << %q{\ "}
      assert_equal text, JSON.parse(Contracts::Lean.new("Shop").string(text))
    end
  end

  def test_the_smallest_reached_span_owns_both_ends
    Hegel.test(test_cases: 50, database: nil) do |tc|
      first = tc.draw(integers(min_value: 3, max_value: 100))
      last = first + tc.draw(integers(min_value: 0, max_value: 12))
      span = Contracts::UnsavedCode::Reached
      reached = [
        span.new(path: "cart.rb", first: first, last: last, through: :cart),
        span.new(path: "item.rb", first: first - 1, last: last + 1, through: :outer),
        span.new(path: "item.rb", first: first, last: last, through: :inner)
      ]
      errors = (first - 2..last + 2).map { |line| { path: "item.rb", line: line } }
      expected = [:outer, *Array.new(last - first + 1, :inner), :outer]
      rows = Contracts::UnsavedCode.within(errors, reached)
      assert_equal errors[1...-1], rows.map { _1.except(:through) }
      assert_equal expected, rows.map { _1.fetch(:through) }
    end
  end
end

# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/overloads"

# Overload lists and calls drawn at random: an overload that the call
# cannot reach never changes the answer, one more reachable overload with a
# type no other gives makes them disagree unless it is the only one the
# call reaches, and an overload reaches
# the smallest call it takes.
class OverloadsPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  O = Sigfactory::Overloads
  SETTINGS = { test_cases: 300, database: nil }.freeze
  NAMES = %w[id note total].freeze

  def overload(tc)
    keywords = tc.draw(arrays(sampled_from(NAMES), max_size: 2)).uniq
    O::Overload.new(
      required: tc.draw(integers(min_value: 0, max_value: 2)), optional: tc.draw(integers(min_value: 0, max_value: 2)),
      rest: tc.draw(booleans), required_keywords: keywords.take(1), optional_keywords: keywords.drop(1),
      rest_keywords: tc.draw(booleans), block: tc.draw(sampled_from([nil, "optional", "required"])),
      returns: tc.draw(sampled_from(%w[A B C])), any: tc.draw(integers(min_value: 0, max_value: 9)).zero?
    )
  end

  def call(tc)
    O::Call.new(
      positionals: tc.draw(integers(min_value: 0, max_value: 3)), splat: tc.draw(booleans),
      keywords: tc.draw(arrays(sampled_from(NAMES), max_size: 2)).uniq, keyword_splat: tc.draw(booleans), block: tc.draw(booleans)
    )
  end

  def test_an_unreachable_overload_changes_nothing_and_a_new_reachable_type_disagrees
    Hegel.test(**SETTINGS) do |tc|
      overloads = Array.new(tc.draw(integers(min_value: 1, max_value: 4))) { overload(tc) }
      shape = call(tc)
      extra = overload(tc)
      if O.reachable?(extra, shape)
        alone = overloads.none? { O.reachable?(_1, shape) }
        assert_equal alone, O.agree?([*overloads, extra.with(returns: "Z")], shape)
      else
        assert_equal O.agree?(overloads, shape), O.agree?([*overloads, extra], shape)
      end
    end
  end

  def test_an_overload_reaches_the_smallest_call_it_takes
    Hegel.test(**SETTINGS) do |tc|
      found = overload(tc)
      smallest = O::Call.new(positionals: found.required, splat: false, keywords: found.required_keywords, keyword_splat: false,
                             block: found.block == "required")
      assert O.reachable?(found, smallest)
      assert O.agree?([found, found.with(returns: found.returns)], smallest)
    end
  end
end

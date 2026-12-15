# frozen_string_literal: true

# Check the counts on shop verdicts without asking tydy to rename a file.
require "minitest/autorun"
require "hegel"
require_relative "refusals"

class RefusalsTest < Minitest::Test
  include Hegel::Syntax::Methods
  Answer = Data.define(:blockers, :assumptions)
  REASONS = ["the receiver is untyped", "a template names price, and the type checker does not read templates",
             "the call goes through the interface ::Parcel::_Record#price, and an object of ::Parcel may stand behind it",
             "the gem shop looks up price by name", "a different reason"].freeze

  def answer(indices)
    Answer.new(indices.map { { "reason" => REASONS.fetch(_1), "path" => "app/views/shop.html.erb" } }, [])
  end

  def test_a_fixed_name_stays_out_of_the_second_denominator_even_when_a_type_is_missing
    counts = Refusals.count([answer([3, 2, 1, 0, 1]), answer([2, 2]), answer([4])])
    assert_equal [1, 0, 1, 0, 1], counts["groups"].values
    assert_equal 1, counts["fixed_names"]
    assert_equal 2, counts["template_lines"]
    assert_equal({ "app/views" => 1 }, counts["unchecked_folders"])
    assert_equal({ "::Parcel::_Record" => 2 }, counts["interfaces"])
  end

  def test_a_route_also_removes_a_success_from_the_second_numerator
    route = Answer.new([], [{ "reason" => "the string names show as an action, which a router calls by name" }])
    counts = Refusals.count([], [route, answer([])])
    assert_equal 1, counts["fixed_names"]
    assert_equal 1, counts["free_renamable"]
  end

  def test_reason_order_cannot_change_the_partition
    Hegel.test(test_cases: 50, seed: 7) do |tc|
      indices = Array.new(5) { tc.draw(integers(min_value: 0, max_value: 4)) }
      counts = Refusals.count([answer(indices), answer(indices.reverse)])
      assert_equal 2, counts["groups"].values.sum
      assert_equal 2, counts["groups"].values.fetch(indices.min)
      assert_equal indices.include?(3) ? 2 : 0, counts["fixed_names"]
    end
  end
end

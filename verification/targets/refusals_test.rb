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

  def test_a_spelled_route_leaves_a_success_free
    route = Answer.new([], [{ "reason" => "the string names show as an action, which a router calls by name" }])
    counts = Refusals.count([], [route, answer([])])
    assert_equal 0, counts["fixed_names"]
    assert_equal 2, counts["free_renamable"]
  end

  def test_a_spelling_in_the_app_does_not_fix_the_name
    ["the string \"price\" names the method by a literal", "send calls the method by name"].each do |reason|
      assert_equal "other", Refusals.kind(reason)
    end
  end

  def test_a_route_or_a_render_that_does_not_spell_the_name_fixes_it
    ["resources :posts on line 3 reaches show by its conventional name",
     "a resources route may reach show without spelling it, and tydy does not read routes",
     "a route on this line reaches PostsController#show without spelling its name",
     "a route may reach show by name: the routes call a method",
     "a route of this file may reach show, and it was not compiled: no text",
     "Rails renders this template by default for show, so its file name follows the action's name"].each do |reason|
      assert_equal "fixed", Refusals.kind(reason), reason
    end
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

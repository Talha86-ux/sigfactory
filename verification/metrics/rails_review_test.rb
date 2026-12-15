# frozen_string_literal: true

# Check the release counts on a shop without downloading or loading gems.
require "minitest/autorun"
require "hegel"
require_relative "rails_standing"

class RailsReviewTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_a_missing_method_is_not_a_changed_body
    list = %w[price label stock].to_h { [_1, { "reviewed" => { "old" => "shop" } }] }
    found = { "label" => ["old"], "price" => ["new"] }
    assert_equal({ "price" => "changed", "label" => "listed", "stock" => "missing" },
                 RailsReview.classify(list, found))
  end

  def test_a_shipped_type_needs_every_body
    premises = %w[price stock].map { |name| { "gem" => "shop", "path" => "item.rb", "key" => name, "bodies" => ["a"] } }
    contracts = [{ "premises" => premises, "typed" => [{ "owner" => "Item", "name" => "price" }] }]
    found = { "shop item.rb price" => ["a"] }
    assert_empty RailsReview.shipped(contracts, found)
    found["shop item.rb stock"] = ["b"]
    assert_empty RailsReview.shipped(contracts, found)
    found["shop item.rb stock"] = ["a"]
    assert_equal ["Item#price"], RailsReview.shipped(contracts, found)
  end

  def test_only_the_named_observer_can_vouch_for_the_same_body
    Hegel.test(test_cases: 40, database: nil) do |tc|
      digest = tc.draw(integers(min_value: 0, max_value: 100))
      seen = tc.draw(integers(min_value: 0, max_value: 100))
      closures = { "sale" => { "price" => seen }, "stock" => { "price" => digest } }
      assert_equal digest == seen, RailsStanding.observed?("price", digest, ["sale"], closures)
      assert RailsStanding.observed?("price", digest, %w[sale stock], closures)
      refute RailsStanding.observed?("price", digest, [], closures)
    end
  end

  def test_diff_counts_both_sides_without_headers
    assert_equal 0, RailsReview.lines("same", "same")
    assert_equal 3, RailsReview.lines("a\nb\n", "a\nc\nd\n")
  end
end

# frozen_string_literal: true

# Check the join on a shop without running the rename tool or booting Rails.
require "minitest/autorun"
require "hegel"
require_relative "controller_variables"
require_relative "../../lib/sigfactory"

class ControllerVariablesTest < Minitest::Test
  include Hegel::Syntax::Methods

  Controller = Data.define(:name)
  SHOP = [Controller.new("OrdersController")].freeze

  def answer(target, *sources)
    Renamable::Answer.new(target:, renamable: false, blockers: [], assumptions: [], causes: sources.each_with_index.to_h { [_2, _1] })
  end

  def test_ranking_counts_distinct_methods_in_any_order
    Hegel.test(test_cases: 40, seed: 3) do |tc|
      n = tc.draw(integers(min_value: 1, max_value: 25))
      cause = "instance variable @order of ::OrdersController"
      answers = n.times.map { answer("::Order#item#{_1}", cause, cause, "instance variable @order of ::Basket") }
      ranked = ControllerVariables.rank(answers, SHOP)
      assert_equal [[["OrdersController", "@order"], n]], ranked.map { |key, targets| [key, targets.size] }
      assert_equal ranked, ControllerVariables.rank(answers.reverse + answers, SHOP)
    end
  end

  def test_no_data_is_not_a_file_with_no_calls
    shop = { "path" => "orders.rb", "kind" => "ruby" }
    assert_raises(RuntimeError) { ControllerVariables.check_calls([]) }
    assert_raises(RuntimeError) { ControllerVariables.check_calls([shop.merge("status" => "no_data")]) }
    assert_nil ControllerVariables.check_calls([shop.merge("calls" => []), { "kind" => "rbs" }])
  end

  def test_ties_at_the_limit_use_the_name
    rows = 16.times.map { answer("::Order#item", "instance variable @item#{_1} of OrdersController") }
    assert_equal rows.map.with_index { |_, i| "@item#{i}" }.sort.first(15),
                 ControllerVariables.rank(rows.reverse, SHOP).map { _1.first.last }
  end

  def test_write_type_and_read_order_are_independent
    path = "orders.rb"
    owner = "::OrdersController"
    writes = %w[@order @cart].zip(%w[untyped ::Cart]).map do |name, type|
      Sigfactory::Results::Assignment.new(path:, line: 2, owner:, name:, type:, within: "show", singleton: false)
    end
    reads = [Sigfactory::Assigned::Variable.new(owner:, name: "@cart", path:, line: 1, reason: "read before show")]
    decisions = Sigfactory::Results.variables(writes).map { _1.to_h.transform_keys(&:to_s) }
    ranked = %w[@order @cart @other].map { [["OrdersController", _1], Set["::Cart#total"]] }
    order, cart, other = ControllerVariables.report(ranked, decisions, writes, reads)
    assert_match(/untyped/, order[:decision]["reason"])
    assert_nil order[:unsettled_read]
    assert_equal "::Cart", cart[:writes].first[:type]
    assert_equal 1, cart[:unsettled_read][:line]
    assert_nil other[:decision]
    assert_empty other[:writes]
  end
end

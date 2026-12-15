# frozen_string_literal: true

require "test_helper"
require "sigfactory/overloads"

# Which overloads a call with an untyped argument can reach, by its shape
# alone, and whether they agree on the type they return.
class OverloadsTest < Minitest::Test
  O = Sigfactory::Overloads

  def overload(returns, required: 0, optional: 0, rest: false, keywords: [], optional_keywords: [], rest_keywords: false, block: nil, any: false)
    O::Overload.new(required:, optional:, rest:, required_keywords: keywords, optional_keywords:, rest_keywords:, block:, returns:, any:)
  end

  def call(positionals = 0, splat: false, keywords: [], keyword_splat: false, block: false)
    O::Call.new(positionals:, splat:, keywords:, keyword_splat:, block:)
  end

  # Model.where: one form takes nothing, the others the conditions.
  WHERE = [
    O::Overload.new(required: 0, optional: 0, rest: false, required_keywords: [], optional_keywords: [], rest_keywords: false, block: nil, returns: "::Order::_WhereChain", any: false),
    O::Overload.new(required: 0, optional: 0, rest: false, required_keywords: [], optional_keywords: %w[id note], rest_keywords: false, block: nil, returns: "::Order::Relation", any: false),
    O::Overload.new(required: 1, optional: 0, rest: false, required_keywords: [], optional_keywords: [], rest_keywords: false, block: nil, returns: "::Order::Relation", any: false),
    O::Overload.new(required: 1, optional: 0, rest: true, required_keywords: [], optional_keywords: [], rest_keywords: false, block: nil, returns: "::Order::Relation", any: false)
  ].freeze

  # Model.find: one id, a list of ids, several ids, or a block.
  FIND = [
    O::Overload.new(required: 1, optional: 0, rest: false, required_keywords: [], optional_keywords: [], rest_keywords: false, block: nil, returns: "::Order", any: false),
    O::Overload.new(required: 1, optional: 0, rest: false, required_keywords: [], optional_keywords: [], rest_keywords: false, block: nil, returns: "::Array[::Order]", any: false),
    O::Overload.new(required: 2, optional: 0, rest: true, required_keywords: [], optional_keywords: [], rest_keywords: false, block: nil, returns: "::Array[::Order]", any: false),
    O::Overload.new(required: 0, optional: 0, rest: false, required_keywords: [], optional_keywords: [], rest_keywords: false, block: "required", returns: "::Order?", any: false)
  ].freeze

  def test_where_gives_the_relation_whichever_form_takes_the_conditions
    assert O.agree?(WHERE, call(keywords: %w[id]))
    assert O.agree?(WHERE, call(1))
    assert O.agree?(WHERE, call(3))
    # A splat may pass nothing, which reaches the chain.
    refute O.agree?(WHERE, call(splat: true))
  end

  def test_find_of_one_untyped_id_can_give_a_record_or_a_list
    refute O.agree?(FIND, call(1))
    assert O.agree?(FIND, call(2))
    assert O.agree?(FIND, call(block: true))
  end

  def test_keywords_go_to_a_method_that_takes_none_as_one_hash
    hash_only = [overload("A", required: 1), overload("B", optional_keywords: %w[id])]
    refute O.agree?(hash_only, call(keywords: %w[id]))
    assert O.agree?(hash_only, call(keywords: %w[nope]))
  end

  def test_required_keywords_and_blocks_take_part
    assert O.reachable?(overload("A", keywords: %w[id]), call(keywords: %w[id]))
    refute O.reachable?(overload("A", keywords: %w[id]), call(1))
    refute O.reachable?(overload("A", keywords: %w[id], optional_keywords: %w[x]), call(keywords: %w[x]))
    assert O.reachable?(overload("A", keywords: %w[id]), call(keyword_splat: true))
    refute O.reachable?(overload("A"), call(block: true))
    refute O.reachable?(overload("A", block: "required"), call)
    assert O.reachable?(overload("A", block: "optional"), call)
    assert O.reachable?(overload("A", any: true), call(4, block: true, keywords: %w[x]))
  end
end

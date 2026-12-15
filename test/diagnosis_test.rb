# frozen_string_literal: true

require "test_helper"

# Diagnosis reads a refused call and the facts, and rewrites Steep's words
# only when the facts explain the refusal.
class DiagnosisTest < Minitest::Test
  STEEP = Sigfactory::Diagnostic.new(
    path: "app/x.rb", line: 3, column: 4, severity: "error", id: "Ruby::UnresolvedOverloading",
    message: "Cannot find compatible overloading of method `where`", model: nil, kind: nil, name: nil, suggestion: nil
  )

  def keyword(name, type = "::String") = Sigfactory::Argument.new(keyword: name, symbol: nil, type: type, at: [3, 10], value_at: [3, 16])
  def symbol(name) = Sigfactory::Argument.new(keyword: nil, symbol: name, type: "::Symbol", at: [3, 10], value_at: [3, 10])

  def rewrite(method, receiver, *arguments)
    Sigfactory::Diagnosis.rewrite(STEEP, Sigfactory::Call.new(method: method, receiver: receiver, arguments: arguments), Shop.facts)
  end

  def test_the_class_a_relation_a_proxy_and_a_record_all_name_the_model
    receivers = %w[singleton(::LineItem) ::LineItem::ActiveRecord_Relation ::LineItem::ActiveRecord_Associations_CollectionProxy]
    (receivers + ["(::LineItem::ActiveRecord_Associations_CollectionProxy & ::OrderListing)"]).each do |receiver|
      assert_equal "LineItem has no column skus. Did you mean sku? (columns: id, order_id, sku, quantity, unit_price, created_at, updated_at)",
                   rewrite("where", receiver, keyword("skus")).message, receiver
    end
    assert_equal "missing_column", rewrite("update", "::LineItem?", keyword("skus")).kind
  end

  def test_a_name_with_nothing_close_gets_no_suggestion
    diagnostic = rewrite("includes", "singleton(::LineItem)", symbol("warehouse"))
    assert_equal "LineItem has no association warehouse. (associations: order)", diagnostic.message
    assert_nil diagnostic.suggestion
    assert_equal [3, 10], [diagnostic.line, diagnostic.column]
  end

  def test_a_condition_closest_to_an_association_names_the_association
    diagnostic = rewrite("where", "singleton(::LineItem)", keyword("ordr", "::Order"))
    assert_equal ["LineItem has no association ordr. Did you mean order? (associations: order)", "missing_association"],
                 [diagnostic.message, diagnostic.kind]
  end

  def test_a_singular_name_suggests_the_plural_association
    assert_equal "Coupon has no association order. Did you mean orders? (associations: orders)",
                 rewrite("joins", "singleton(::Coupon)", symbol("order")).message
  end

  def test_a_wrong_value_is_named_at_the_value
    diagnostic = rewrite("where", "singleton(::LineItem)", keyword("quantity", "::String"))
    assert_equal ["LineItem.quantity takes Integer, not String.", 3, 16],
                 [diagnostic.message, diagnostic.line, diagnostic.column]
  end

  def test_a_record_that_may_not_be_saved_is_its_model_to_a_keyword
    unsaved = "(::Order & ::Order::_Unsaved)"
    assert_equal "LineItem.quantity takes Integer, not String.",
                 rewrite("new", "singleton(::LineItem)", keyword("order", unsaved), keyword("quantity", "::String")).message
    assert_equal "LineItem.order takes Order, not Coupon.",
                 rewrite("new", "singleton(::LineItem)", keyword("order", "(::Coupon & ::Coupon::_Unsaved)")).message
    assert_equal "missing_column", rewrite("update", "(::LineItem & ::LineItem::_Unsaved)", keyword("skus")).kind
  end

  def test_what_the_facts_do_not_explain_keeps_steeps_words
    assert_equal STEEP, rewrite("where", "singleton(::Report)", keyword("nme"))
    assert_equal STEEP, rewrite("where", "singleton(::LineItem)", keyword("sku"))
    assert_equal STEEP, rewrite("count", "singleton(::LineItem)", keyword("skus"))
    assert_equal STEEP, rewrite("where", "untyped", keyword("skus"))
  end
end

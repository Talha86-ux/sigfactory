# frozen_string_literal: true

require "test_helper"

# Diagnosis reads a refused call and the facts, and rewrites Steep's words
# only when the facts explain the refusal.
class DiagnosisTest < Minitest::Test
  STEEP = Sigfactory::Diagnostic.new(
    path: "app/x.rb", line: 3, column: 4, severity: "error", id: "Ruby::UnresolvedOverloading",
    message: "Cannot find compatible overloading of method `where`", model: nil, kind: nil, name: nil, suggestion: nil, nil_read: nil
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

  NO_METHOD = STEEP.with(id: "Ruby::NoMethod", message: "Type `(::String | nil)` does not have method `strip`")

  def read(reader, receiver: nil, value: "(::String | nil)", method: "strip") = Sigfactory::Read.new(reader:, receiver:, value:, method:)

  def reached(kind, name, *names, condition: nil, owner: "LineItem")
    Sigfactory::Unsaved::Reached.new(owner:, path: "app/x.rb", first: 1, last: 9, names:, root: Sigfactory::Unsaved::Root.new(kind:, name:, condition:))
  end

  def unsaved(read, reached = nil) = Sigfactory::Diagnosis.rewrite(NO_METHOD, read, Shop.facts, reached)

  # The record's type says that it may not be saved, whatever made it.
  # The place of the diagnostic stays the refused call's.
  def test_a_read_on_a_record_that_may_not_be_saved_names_the_column_and_new
    ["(::LineItem & ::LineItem::_Unsaved)", "::LineItem & ::LineItem::_Unsaved"].each do |receiver|
      diagnostic = unsaved(read("sku", receiver:))
      assert_equal "LineItem#sku can be nil on a record from LineItem.new until it is saved. nil has no method strip.", diagnostic.message, receiver
      assert_equal ["LineItem", "unsaved_read", "sku", nil, 3, 4], [diagnostic.model, diagnostic.kind, diagnostic.name, diagnostic.suggestion, diagnostic.line, diagnostic.column]
    end
  end

  # An alias reads what its column reads: nil before the write when the
  # column is NOT NULL, and nil in a row too when it is not.
  def test_an_alias_of_a_column_the_row_would_hold_reads_nil_as_the_column_does
    facts = Shop.facts
    aliased = facts.with(models: facts.models.map { _1.name == "LineItem" ? _1.with(aliases: { "code" => "sku" }) : _1 })
    diagnostic = Sigfactory::Diagnosis.rewrite(NO_METHOD, read("code", value: "::String?"), aliased, reached(:block, "validate"))
    assert_equal "LineItem#code can be nil here. This validate block runs before the record is saved. nil has no method strip.", diagnostic.message
    assert_same NO_METHOD, unsaved(read("remark", receiver: "(::Order & ::Order::_Unsaved)"))
  end

  # What Rails runs, then the calls on self from there to the code.
  def test_a_read_on_self_says_what_makes_the_code_run_before_the_write
    said = lambda do |*root, **options|
      unsaved(read("sku"), reached(*root, **options)).message.delete_prefix("LineItem#sku can be nil here. ").delete_suffix(" nil has no method strip.")
    end
    assert_equal "This validate block runs before the record is saved.", said.call(:block, "validate")
    assert_equal "This before_save if: block runs before the record is saved.", said.call(:block, "before_save", condition: "if")
    assert_equal "check runs before the record is saved: a validate block calls it.", said.call(:block, "validate", "check")
    assert_equal "label runs before the record is saved: a validate block calls it through check, tidy.", said.call(:block, "validate", "check", "tidy", "label")
    assert_equal "check runs before the record is saved: it is a validate callback.", said.call(:callback, "validate", "check")
    assert_equal "priced? runs before the record is saved: it is a before_save unless: condition.", said.call(:callback, "before_save", "priced?", condition: "unless")
    assert_equal "tidy runs before the record is saved: the before_save callback check calls it.", said.call(:callback, "before_save", "check", "tidy")
    assert_equal "label runs before the record is saved: the before_save callback check calls it through tidy.", said.call(:callback, "before_save", "check", "tidy", "label")
    assert_equal "The writer label= can run before the record is saved.", said.call(:writer, "label=")
    assert_equal "tidy can run before the record is saved: the writer label= calls it.", said.call(:writer, "label=", "tidy")
    assert_equal "initialize runs before the record is saved.", said.call(:initialize, "initialize")
    assert_equal "tidy runs before the record is saved: initialize calls it through check.", said.call(:initialize, "initialize", "check", "tidy")
  end

  # A method that nothing Rails runs before the write reaches reads nil
  # only when the app's own code calls it on such a record, so the
  # sentence says if and names the method.
  def test_a_read_in_a_method_taken_to_run_on_a_saved_record_says_if
    diagnostic = unsaved(read("sku"), reached(:method, "label"))
    assert_equal "LineItem#sku can be nil if label runs before the record is saved. nil has no method strip.", diagnostic.message
    assert_equal ["LineItem", "unsaved_read", "sku"], [diagnostic.model, diagnostic.kind, diagnostic.name]
  end

  # The checker's words stand wherever the facts do not say that the read
  # is nil only because the row is not written: a value that is not nil, a
  # column that can be nil in a row, an attribute with no column, a record
  # of the saved type, code that nothing runs before the write, and a
  # class that is no model.
  def test_a_read_the_unsaved_record_does_not_explain_keeps_the_checkers_words
    block = reached(:block, "validate")
    order = reached(:block, "validate", owner: "Order")
    assert_same NO_METHOD, unsaved(read("sku", value: "::String"), block)
    assert_same NO_METHOD, unsaved(read("note", value: "::String?"), order)
    assert_same NO_METHOD, unsaved(read("gift_wrap", value: "bool?"), order)
    assert_same NO_METHOD, unsaved(read("sku", receiver: "::LineItem"), block)
    assert_same NO_METHOD, unsaved(read("sku", receiver: "(::LineItem | nil)"), block)
    assert_same NO_METHOD, unsaved(read("sku"))
    assert_same NO_METHOD, unsaved(read("sku"), reached(:block, "validate", owner: "Checkout"))
    assert_same NO_METHOD, unsaved(read("sku", receiver: "(::Checkout & ::Checkout::_Unsaved)"))
  end
end

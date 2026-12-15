# frozen_string_literal: true

# What the contract writes for a made-up has_many through: the
# collection's interface again from the target's rows without create!,
# with first!, and a query and a where-chain interface whose steps give
# the query, with delete_all and without destroy_all. The certificate
# holds where, not, and first! to that, and fails on a write method that
# came back or a step that lost the query.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../application/portable_models"
require_relative "through_collections"

class ThroughCollectionsTest < Minitest::Test
  include Contracts::ContractCase

  WHERE = "  def where: (::Item::query_attributes) -> ::Item::_Query\n" \
    "           | () -> ::Item::_WhereChain\n" \
    "           | (::String, *untyped) -> ::Item::_Query\n" \
    "           | (::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> ::Item::_Query\n"
  ROWS = "interface ::Item::_Rows\n#{WHERE}" \
    "  def order: (*untyped) -> ::Item::_Query\n" \
    "  def create!: () -> ::Item\n" \
    "end\n" \
    "interface ::Item::_Query\n#{WHERE}" \
    "  def order: (*untyped) -> ::Item::_Query\n" \
    "  def limit: (::Integer) -> ::Item::_Query\n" \
    "  def includes: (*untyped) -> ::Item::_Query\n" \
    "  def destroy_all: () -> ::Array[::Item]\n" \
    "  def first!: () -> ::Item\n" \
    "end\n" \
    "interface ::Item::_WhereChain\n" \
    "  def not: (::Item::query_attributes) -> ::Item::_Query\n" \
    "         | (::String, *untyped) -> ::Item::_Query\n" \
    "end\n"

  def row(owner = "Account")
    { owner:, name: "items", interface: "::#{owner}::_ItemsThrough", target: "Item", through: "orders" }
  end

  def initial(row) = "interface #{row.fetch(:interface)}\n#{PortableModels.collection_readers('Item')}end\n"

  def report(rows, collection: true)
    { contracts: { through_associations: { written: true, rows: } },
      model_queries: { models: [{ name: "Item", collection: }] } }
  end

  def test_the_collection_and_its_relations_give_the_query
    text, written = written("through_collections", text: ROWS + initial(row), report: report([row]))
    assert_includes text, "interface ::Account::_ItemsThrough\n  def where: (::Item::query_attributes) -> ::Account::_ItemsThroughQuery\n"
    collection = text[/^interface ::Account::_ItemsThrough\n.*?^end\n/m]
    refute_includes collection, "create!"
    assert_includes collection, "  def first!: () -> ::Item\nend\n"
    query = text[/^interface ::Account::_ItemsThroughQuery\n.*?^end\n/m]
    refute_includes query, "destroy_all"
    assert_includes query, "  def limit: (::Integer) -> ::Account::_ItemsThroughQuery\n"
    assert_includes query, "  def delete_all: () -> ::Integer\nend\n"
    assert_includes text, "interface ::Account::_ItemsThroughWhereChain\n  def not: (::Item::query_attributes) -> ::Account::_ItemsThroughQuery\n"
    assert_equal [true], written.fetch(:refined).map { _1[:refined] }
  end

  def test_a_target_without_a_collection_is_left_as_it_is
    text, written = written("through_collections", text: ROWS + initial(row), report: report([row], collection: false))
    assert_equal [ROWS + initial(row), []], [text, written.fetch(:refined)]
  end

  def certify(text, rows)
    certified("through_collections", report: { refined: rows.map { _1.transform_keys(&:to_s) } }, signatures: text)
  end

  def test_each_negated_table_keeps_the_through_query
    rows = ROWS.sub(/(def not:.*\n.*\n)/) { "#{$1}         | ({ shelves: ::Shelf::query_attributes }) -> ::Item::_Query\n" }
    text, = written("through_collections", text: rows + initial(row), report: report([row]))
    assert_equal [true, ""], certify(text, [row])
    shape = "({ shelves: ::Shelf::query_attributes }) -> ::Account::_ItemsThroughQuery"
    assert_includes text, shape
    refute certify(text.sub(shape, shape.sub("shelves:", "items:")), [row]).first
    refute certify(text.sub(shape, shape.sub(/ -> .*/, " -> ::Item::_Query")), [row]).first
  end

  def test_the_certificate_holds_the_shape_with_the_roles_in_place
    text, = written("through_collections", text: ROWS + initial(row), report: report([row]))
    ok, printed = certify(text, [row])
    assert ok, printed
    created = text.sub("  def first!: () -> ::Item\nend\ninterface ::Account::_ItemsThroughQuery",
      "  def first!: () -> ::Item\n  def create!: () -> ::Item\nend\ninterface ::Account::_ItemsThroughQuery")
    refute_equal text, created
    refute certify(created, [row]).first
    lost = text.sub("(::Item::query_attributes) -> ::Account::_ItemsThroughQuery", "(::Item::query_attributes) -> ::Item::_Query")
    refute_equal text, lost
    refute certify(lost, [row]).first
  end

  LONG = "Archived#{'Parcel' * 16}Owner"

  def test_the_certificate_takes_many_collections_and_a_long_name
    rows = (1..MANY).map { row("Owner#{_1}") } + [row(LONG)]
    text, written = written("through_collections", text: ROWS + rows.map { initial(_1) }.join, report: report(rows))
    assert_equal MANY + 1, written.fetch(:refined).size
    ok, printed = certify(text, rows)
    assert ok, printed
  end

  # A line of the long-named collection that names another model's query
  # keeps that long name after the roles are put in place, so Lean
  # refuses it.
  def test_another_models_query_on_a_long_name_is_refused
    rows = [row(LONG), row("#{LONG}2")]
    text, = written("through_collections", text: ROWS + rows.map { initial(_1) }.join, report: report(rows))
    other = text.sub("def limit: (::Integer) -> ::#{LONG}::_ItemsThroughQuery", "def limit: (::Integer) -> ::#{LONG}2::_ItemsThroughQuery")
    refute_equal text, other
    other = other.sub("def first!: () -> ::Item\nend\ninterface ::#{LONG}::_ItemsThroughQuery",
      "def first!: () -> ::#{LONG}2::_ItemsThrough\nend\ninterface ::#{LONG}::_ItemsThroughQuery")
    refute certify(other, rows).first
    first = text.sub("def first!: () -> ::Item\nend\ninterface ::#{LONG}::_ItemsThroughQuery",
      "def first!: () -> ::#{LONG}::_ItemsThroughQuery\nend\ninterface ::#{LONG}::_ItemsThroughQuery")
    refute_equal text, first
    refute certify(first, rows).first
  end

  def test_the_roles_stop_on_a_shared_name_or_a_letter_in_the_text
    assert_raises(RuntimeError) { Contracts::ThroughCollections.roles("::Item", "::Item", "::C") }
    assert_raises(RuntimeError) { Contracts::ThroughCollections.roles("::A", "::B", "::C", "::D") }
    roles = Contracts::ThroughCollections.roles("::Item", "::A::_Q", "::A::_C")
    assert_equal "(T::query_attributes) -> Q", roles.("(::Item::query_attributes) -> ::A::_Q")
    assert_equal "(::B::Item, ::Items) -> T", roles.("(::B::Item, ::Items) -> ::Item")
    assert_raises(RuntimeError) { roles.("[T] (T) -> ::Item") }
  end
end

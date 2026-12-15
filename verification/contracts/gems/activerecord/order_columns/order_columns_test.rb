# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: order over the
# typed columns and last on the class, the relation, and the collection,
# with the class's own order or last kept, and the Arel declaration once
# after the sheets.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "order_columns"

class OrderColumnsTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::OrderColumns::SEEN.transform_keys(&:to_s)

  def sheet(body, name: "Parcel", columns: %w[id label], write: %w[id label])
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    model = { columns: columns.map { { name: _1, type: "::String?", kind: :string } }, blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      write.each { sheet.key(_1, write: "::String?", where: "::String?", pluck: "::String?") }
      sheet.found(collection: true)
    end
  end

  def test_order_and_last_go_on_the_class_the_relation_and_the_collection
    parcel = sheet("")
    text, report = written("order_columns", models: [parcel], sources: {}, parts: [:finders], seen: SEEN)
    assert_equal "", text
    order = Contracts::OrderColumns.order_members(%w[id label], "::Parcel")
    assert_includes order, %(  def order: ((:id | :label), *(:id | :label)) -> ::Parcel::_Query\n)
    assert_includes order, %(| ({ ?id: (:asc | :desc), ?label: (:asc | :desc) }) -> ::Parcel::_Query\n)
    assert_includes parcel.members(:model), order.sub("def order", "def self.order")
    assert_includes parcel.members(:model), "  def self.last: (?nil) -> ::Parcel?\n"
    assert_includes parcel.members(:relation), order
    assert_includes parcel.members(:collection), "  def last: (?nil) -> ::Parcel?\n          | (::Integer) -> ::Array[::Parcel]\n"
    assert_equal %w[id label], parcel.facts.fetch(:order_columns)
    assert_equal [Contracts::OrderColumns::ARELS], parcel.facts.fetch(:after_sheets)
    assert_equal [{ name: "Parcel", order_columns: %w[id label], raw: true, class_order: true, class_last: true, collection: true }],
      report.fetch(:models)
  end

  # A column with no type to write is no order column, and a class that
  # defines order or last keeps its own.
  def test_untyped_columns_and_the_class_s_own_methods_are_left_out
    parcel = sheet("def self.order(*) = all\ndef self.last = nil", columns: %w[id label weight], write: %w[id])
    _, report = written("order_columns", models: [parcel], sources: {}, parts: [:finders], seen: SEEN)
    refute_includes parcel.members(:model), "def self.order"
    refute_includes parcel.members(:model), "def self.last"
    assert_includes parcel.members(:relation), "  def order: ((:id), *(:id)) -> ::Parcel::_Query\n"
    assert_equal [{ name: "Parcel", order_columns: %w[id], raw: true, class_order: false, class_last: false, collection: true }],
      report.fetch(:models)
  end

  def test_a_model_with_no_typed_column_gets_last_and_no_order
    parcel = sheet("", write: [])
    written("order_columns", models: [parcel], sources: {}, parts: [:finders], seen: SEEN)
    refute_includes parcel.members(:relation), "def order"
    assert_includes parcel.members(:relation), "  def last: (?nil) -> ::Parcel?\n"
  end

# Where the files of the finders do not stand, the relation still takes
# the Symbol and hash forms, which stand on no line, and nothing else
# is written: no Arel, no plain String, no last, nothing on the class or
# the collection. The conformance is not asked.
def test_without_the_finders_the_relation_keeps_the_symbol_and_hash_forms
  parcel = sheet("")
  _, report = written("order_columns", models: [parcel], sources: {}, parts: [])
  assert_equal "  def order: ((:id | :label), *(:id | :label)) -> ::Parcel::_Query\n" \
    "           | ({ ?id: (:asc | :desc), ?label: (:asc | :desc) }) -> ::Parcel::_Query\n", parcel.members(:relation)
  assert_equal "", parcel.members(:model)
  assert_equal "", parcel.members(:collection)
  assert_equal [], parcel.facts.fetch(:after_sheets)
  assert_equal %w[id label], parcel.facts.fetch(:order_columns)
  assert_equal [{ name: "Parcel", order_columns: %w[id label], raw: false, class_order: false, class_last: false, collection: true }],
    report.fetch(:models)
end

def test_a_conformance_that_saw_otherwise_stops_the_run
    error = assert_raises(RuntimeError) do
      written("order_columns", models: [sheet("")], sources: {}, parts: [:finders], seen: SEEN.merge("raw_sql" => false))
    end
    assert_match(/raw_sql/, error.message)
  end
end

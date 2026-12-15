# frozen_string_literal: true

# Holds the certificate of the query condition contract to what it is
# for: Lean accepts the records and the overloads the contract writes, and
# refuses a key's value narrowed or widened, a key left out or required,
# the table's key left out, and an overload of where, create!, where.not,
# first!, first, or destroy_all left out or changed, also for a model with many
# columns. Each case runs `certify` and Lean on a made-up output folder,
# so it needs `lean` and no application.

require "minitest/autorun"
require "json"
require_relative "../../../contract_case"
require_relative "../../../../readers/schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "query_conditions"

class QueryConditionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::QueryConditions::SEEN.transform_keys(&:to_s)
  TIME = Contracts::QueryConditions::TIME_INPUT

  COLUMNS = { "id" => "::Integer?", "label" => "::String?", "seen_at" => TIME }.freeze

  def sheet(columns, relation: nil, strings: nil)
    klass = Schema.parse("class Parcel < ApplicationRecord\nend").first
    model = { table: "parcels", blocked: [], columns: columns.map { |name, type| { name:, type: } } + [{ name: "weight" }],
      associations: [{ kind: :belongs_to, name: "shelf", type: "::Shelf?" }] }
    PortableModelSheet.new("Parcel", model, klass).tap do |sheet|
      columns.merge("shelf" => "::Shelf?").each { |key, type| sheet.key(key, write: type, where: type, pluck: type) }
      sheet.found(collection: true, where_relation: relation, key_strings: strings)
    end
  end

  # What the contract writes for the columns, as the stage writes it, and
  # the report it notes.
  def output(columns = COLUMNS, relation: nil, joined: false, strings: nil)
    parcel = sheet(columns, relation:, strings:)
    models = [parcel]
    if joined
      shelf = PortableModelSheet.new("Shelf", { table: "shelves", stem: "shelf", columns: [], associations: [] }, parcel.klass)
      shelf.found(collection: false)
      shelf.key("id", write: "::Integer?", where: "::Integer?", pluck: "::Integer?")
      models << shelf
    end
    _, report = written("query_conditions", models:, sources: {}, seen: SEEN)
    text = "class ::Parcel\n#{parcel.members(:model)}end\n" \
      "interface ::Parcel::_Rows\n#{parcel.members(:collection)}end\n" \
      "interface ::Parcel::_WhereChain\n#{parcel.members(:chain)}end\n" \
      "interface ::Parcel::_Query\n#{parcel.members(:relation)}end\n"
    [text, { models: JSON.parse(JSON.generate(report.fetch(:models).take(1))) }]
  end

  def certify(text, report) = certified("query_conditions", report:, signatures: text)

  def test_the_written_records_and_overloads_are_accepted_and_each_change_is_refused
    text, report = output
    assert_certificate(
      "a value narrowed: the record taken out of the table's key" => [" | ::ActiveRecord::Base, ?label", ", ?label"],
      "a value widened: a record added to an association's key" => ["?shelf: ::Shelf? | ::Array[::Shelf?] | ::Set[::Shelf?],", "?shelf: ::Shelf? | ::Array[::Shelf?] | ::Set[::Shelf?] | ::ActiveRecord::Base,"],
      "a key left out: a loose column" => ["?weight: untyped, ", ""],
      "a key required: the table's key" => [", ?parcels: {", ", parcels: {"],
      "a key left out: a typed column" => ["?label: ::String?, ", ""],
      "an overload left out: where with no argument" => ["           | () -> ::Parcel::_WhereChain\n", ""],
      "an overload changed: create! of an Array" => ["(::Array[::Parcel::create_attributes]) -> ::Array[::Parcel]", "(::Array[::Parcel::create_attributes]) -> ::Parcel"],
      "an overload changed: first! that gives nil" => ["  def first!: () -> ::Parcel\n", "  def first!: () -> ::Parcel?\n"],
      "last! takes no count" => ["  def last!: () -> ::Parcel\n", "  def last!: (Integer) -> ::Parcel\n"],
      "take! cannot give nil" => ["  def take!: () -> ::Parcel\n", "  def take!: () -> ::Parcel?\n"],
      "or requires the same model" => ["  def or: (::Parcel::_Query) -> ::Parcel::_Query\n", "  def or: (untyped) -> ::Parcel::_Query\n"],
      "an overload changed: first that never gives nil" => ["  def first: () -> ::Parcel?\n", "  def first: () -> ::Parcel\n"],
      "an overload left out: first of a count" => ["           | (::Integer) -> ::Array[::Parcel]\n", ""],
      "an overload changed: find_signed that never gives nil" => ["?on_rotation: untyped) -> ::Parcel?\n", "?on_rotation: untyped) -> ::Parcel\n"],
      "an overload changed: destroy_all that gives untyped" => ["  def destroy_all: () -> ::Array[::Parcel]\n", "  def destroy_all: () -> untyped\n"],
      "an overload changed: where.not that takes untyped" => ["  def not: (::Parcel::query_attributes) -> ::Parcel::_Query\n", "  def not: (untyped) -> ::Parcel::_Query\n"]
    ) { |*change| certify(change.empty? ? text : text.sub(*change), report) }
  end

  # An id that the integer keys contract says takes a String has the
  # String and a list of them after the record, and no other key has them.
  def test_an_id_that_takes_a_string_has_both_arms_and_only_there
    text, report = output(strings: "::String")
    assert_includes text, "?id: ::Integer? | ::Array[::Integer?] | ::Set[::Integer?] | ::Range[(::Integer | nil)] | ::ActiveRecord::Base | ::String | ::Array[::String],"
    assert_certificate(
      "a String left out of the id" => [" | ::ActiveRecord::Base | ::String | ::Array[::String], ?label", " | ::ActiveRecord::Base | ::Array[::String], ?label"],
      "a list of Strings left out of the id" => [" | ::ActiveRecord::Base | ::String | ::Array[::String], ?label", " | ::ActiveRecord::Base | ::String, ?label"],
      "a String added to another key" => ["?label: ::String? | ::Array[::String?] | ::Set[::String?] | ::Range[(::String | nil)],",
        "?label: ::String? | ::Array[::String?] | ::Set[::String?] | ::Range[(::String | nil)] | ::String | ::Array[::String],"]
    ) { |*change| certify(change.empty? ? text : text.sub(*change), report) }
    plain, plain_report = output
    taken, = certify(plain.sub(" | ::ActiveRecord::Base, ?label", " | ::ActiveRecord::Base | ::String | ::Array[::String], ?label"), plain_report)
    refute taken
  end

  def test_a_negated_table_requires_its_own_record_and_a_copy_keeps_the_receiver
    text, report = output(joined: true)
    assert_includes text, "({ shelves: ::Shelf::query_attributes }) -> ::Parcel::_Query"
    assert_certificate(
      "the wrong table's record" => ["shelves: ::Shelf::query_attributes", "shelves: ::Parcel::query_attributes"],
      "an unknown table" => ["shelves: ::Shelf", "items: ::Shelf"],
      "a scope that loses the model" => ["def none: () -> ::Parcel::_Query", "def none: () -> untyped"],
      "a missing copy" => ["  def dup: () -> self\n", ""],
      "a copy that loses the receiver" => ["def dup: () -> self", "def dup: () -> untyped"]
    ) { |*change| certify(change.empty? ? text : text.sub(*change), report) }
  end

  # A relation that a contract before names is the last value of every
  # typed key, and of no loose one.
  def test_the_relation_of_each_typed_key_is_accepted_and_not_left_out
    text, report = output(relation: "::ActiveRecord::_Subquery")
    assert_certificate(
      "the relation left out of a typed key" => [" | ::ActiveRecord::_Subquery, ?label", ", ?label"],
      "the relation added to a loose key" => ["?weight: untyped", "?weight: untyped | ::ActiveRecord::_Subquery"]
    ) { |*change| certify(change.empty? ? text : text.sub(*change), report) }
  end

  # A model with many columns: one theorem holds its whole record.
  def test_many_columns_are_accepted
    columns = (1..60).to_h { ["column_#{_1}", "::Integer?"] }
    assert_equal [true, ""], certify(*output(columns))
  end
end

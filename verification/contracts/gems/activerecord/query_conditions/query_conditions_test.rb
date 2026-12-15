# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: the create and
# query records, with the values the rule gives each key and the table's
# own key, and where, create!, where.not, and the finders on the class,
# the relation, and the collection, with the class's own where kept.

require "minitest/autorun"
require "hegel"
require_relative "../../../contract_case"
require_relative "../../../../readers/schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "query_conditions"

class QueryConditionsTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  SEEN = Contracts::QueryConditions::SEEN.transform_keys(&:to_s)
  TIME = Contracts::QueryConditions::TIME_INPUT

  def sheet(body, name: "Parcel", table: "parcels")
    klass = Schema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    model = { table:, blocked: [],
      columns: [{ name: "id", type: "::Integer?" }, { name: "label", type: "::String?" }, { name: "seen_at", type: TIME },
        { name: "weight" }],
      associations: [{ kind: :belongs_to, name: "shelf", type: "::Shelf?" }, { kind: :belongs_to, name: "stamp" }] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      { "id" => "::Integer?", "label" => "::String?", "seen_at" => TIME, "shelf" => "::Shelf?" }.each do |key, type|
        sheet.key(key, write: type, where: type, pluck: type)
      end
      sheet.found(collection: true)
    end
  end

  def test_the_records_and_the_methods_go_on_the_class_the_relation_and_the_collection
    parcel = sheet("")
    text, report = written("query_conditions", models: [parcel], sources: {}, seen: SEEN)
    assert_equal "", text
    model = parcel.members(:model)
    assert_includes model, "  type create_attributes = { ?id: ::Integer?, ?label: ::String?, ?seen_at: #{TIME}, ?shelf: ::Shelf? }\n"
    fields = "?id: ::Integer? | ::Array[::Integer?] | ::Set[::Integer?] | ::Range[(::Integer | nil)] | ::ActiveRecord::Base, " \
      "?label: ::String? | ::Array[::String?] | ::Set[::String?] | ::Range[(::String | nil)], " \
      "?seen_at: #{TIME} | ::Array[#{TIME}] | #{Contracts::QueryConditions::TIME_RANGE}, " \
      "?shelf: ::Shelf? | ::Array[::Shelf?] | ::Set[::Shelf?], ?weight: untyped, ?stamp: untyped"
    assert_includes model, "  type query_attributes = { #{fields}, ?parcels: { #{fields} } }\n"
    assert_includes model, "  def self.none: () -> ::Parcel::_Query\n"
    %i[relation collection].each { assert_includes parcel.members(_1), "  def none: () -> ::Parcel::_Query\n" }
    assert_includes model, "  def self.where: (::Parcel::query_attributes) -> ::Parcel::_Query\n"
    assert_includes model, "  def self.create!: (?::Parcel::create_attributes) -> ::Parcel\n"
    assert_includes parcel.members(:relation), "  def where: (::Parcel::query_attributes) -> ::Parcel::_Query\n"
    assert_includes parcel.members(:relation), "  def first!: () -> ::Parcel\n"
    assert_includes parcel.members(:relation), "  def first: () -> ::Parcel?\n           | (::Integer) -> ::Array[::Parcel]\n" \
      "  def find_signed: (untyped signed_id, ?purpose: untyped, ?on_rotation: untyped) -> ::Parcel?\n"
    assert_includes parcel.members(:collection), "  def create!: (?::Parcel::create_attributes) -> ::Parcel\n"
    assert_includes parcel.members(:chain), "  def not: (::Parcel::query_attributes) -> ::Parcel::_Query\n"
    assert_includes parcel.members(:left), "  def where: (::Parcel::query_attributes) -> ::Parcel::_Query\n"
    assert_equal({ class_where: true, class_create: true }, parcel.facts.slice(:class_where, :class_create))
    row = report.fetch(:models).first
    assert_equal "parcels", row.fetch(:table_key)
    assert_equal [%w[id column], %w[label column], %w[seen_at column], %w[shelf association], %w[weight loose], %w[stamp loose]],
      row.fetch(:keys).map { [_1.fetch(:name), _1.fetch(:kind).to_s] }
  end

  def test_a_negated_table_names_one_other_record_and_never_shadows_a_key
    Hegel.test(test_cases: 50, seed: 12) do |tc|
      table = tc.draw(sampled_from(%w[shelves bins label parcels not-a-name]))
      copies = tc.draw(integers(min_value: 0, max_value: 2))
      parcel = sheet("")
      others = copies.times.map do |index|
        sheet("", name: "Shelf#{index}", table: table).tap { _1.model[:stem] = "shelf" }
      end
      written("query_conditions", models: [parcel, *others], sources: {}, seen: SEEN)
      lines = parcel.members(:chain).lines.grep(/\{ /)
      if copies == 1 && %w[shelves bins].include?(table)
        assert_equal ["         | ({ #{table}: ::Shelf0::query_attributes }) -> ::Parcel::_Query\n"], lines
      else
        assert_empty lines
      end
    end
  end

  # A class that defines where or create! on itself keeps its own.
  def test_a_class_keeps_its_own_where_and_create
    parcel = sheet("def self.none = super\ndef self.where(*) = super\ndef self.create!(*) = super")
    written("query_conditions", models: [parcel], sources: {}, seen: SEEN)
    refute_includes parcel.members(:model), "def self.none:"
    refute_includes parcel.members(:model), "def self.where:"
    refute_includes parcel.members(:model), "def self.create!:"
    assert_equal({ class_where: false, class_create: false }, parcel.facts.slice(:class_where, :class_create))
  end

  def test_a_range_and_a_set_for_one_class_or_nil_and_a_record_for_an_integer_id
    rule = Contracts::QueryConditions
    assert_equal "::Integer? | ::Array[::Integer?] | ::Set[::Integer?] | ::Range[(::Integer | nil)] | ::ActiveRecord::Base", rule.where_column("::Integer?")
    assert_equal "::Keeper? | ::Array[::Keeper?] | ::Set[::Keeper?]", rule.where_association("::Keeper?")
    assert_equal "::String | ::Integer | nil | ::Array[::String | ::Integer | nil]", rule.where_column("::String | ::Integer | nil")
  end

  # The integer keys contract says that the id key takes a String too;
  # no other key does.
  def test_an_id_key_that_takes_a_string_takes_one_and_a_list
    parcel = sheet("")
    parcel.found(key_strings: "::String")
    written("query_conditions", models: [parcel], sources: {}, seen: SEEN)
    where = parcel.members(:model)[/type query_attributes = .*$/]
    assert_includes where, "?id: ::Integer? | ::Array[::Integer?] | ::Set[::Integer?] | ::Range[(::Integer | nil)] | ::ActiveRecord::Base | ::String | ::Array[::String],"
    assert_includes where, "?label: ::String? | ::Array[::String?] | ::Set[::String?] | ::Range[(::String | nil)],"
  end

  def test_the_members_stand_only_on_what_the_conformance_saw
    assert_raises(RuntimeError) { written("query_conditions", models: [sheet("")], sources: {}, seen: SEEN.merge("record_id" => false)) }
  end
end

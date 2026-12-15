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
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "query_conditions"

class QueryConditionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::QueryConditions::SEEN.transform_keys(&:to_s)
  TIME = Contracts::QueryConditions::TIME_INPUT

  COLUMNS = { "id" => "::Integer?", "label" => "::String?", "seen_at" => TIME }.freeze

  def sheet(columns, relation: nil)
    klass = PortableSchema.parse("class Parcel < ApplicationRecord\nend").first
    model = { table: "parcels", blocked: [], columns: columns.map { |name, type| { name:, type: } } + [{ name: "weight" }],
      associations: [{ kind: :belongs_to, name: "shelf", type: "::Shelf?" }] }
    PortableModelSheet.new("Parcel", model, klass).tap do |sheet|
      columns.merge("shelf" => "::Shelf?").each { |key, type| sheet.key(key, write: type, where: type, pluck: type) }
      sheet.found(collection: true, where_relation: relation)
    end
  end

  # What the contract writes for the columns, as the stage writes it, and
  # the report it notes.
  def output(columns = COLUMNS, relation: nil)
    parcel = sheet(columns, relation:)
    _, report = written("query_conditions", models: [parcel], sources: {}, seen: SEEN)
    text = "class ::Parcel\n#{parcel.members(:model)}end\n" \
      "interface ::Parcel::_Rows\n#{parcel.members(:collection)}end\n" \
      "interface ::Parcel::_WhereChain\n#{parcel.members(:chain)}end\n" \
      "interface ::Parcel::_Query\n#{parcel.members(:relation)}end\n"
    [text, { models: JSON.parse(JSON.generate(report.fetch(:models))) }]
  end

  def certify(text, report) = certified("query_conditions", report:, signatures: text)

  def test_the_written_records_and_overloads_are_accepted
    assert_equal [true, ""], certify(*output)
  end

  def test_a_value_narrowed_or_widened_is_refused
    text, report = output
    refute certify(text.sub(" | ::ActiveRecord::Base, ?label", ", ?label"), report).first
    refute certify(text.sub("?shelf: ::Shelf? | ::Array[::Shelf?] | ::Set[::Shelf?],", "?shelf: ::Shelf? | ::Array[::Shelf?] | ::Set[::Shelf?] | ::ActiveRecord::Base,"), report).first
    refute certify(text.sub("?weight: untyped, ", ""), report).first
    refute certify(text.sub(", ?parcels: {", ", parcels: {"), report).first
    refute certify(text.sub("?label: ::String?, ", ""), report).first
  end

  def test_an_overload_left_out_or_changed_is_refused
    text, report = output
    refute certify(text.sub("           | () -> ::Parcel::_WhereChain\n", ""), report).first
    refute certify(text.sub("(::Array[::Parcel::create_attributes]) -> ::Array[::Parcel]", "(::Array[::Parcel::create_attributes]) -> ::Parcel"), report).first
    refute certify(text.sub("  def first!: () -> ::Parcel\n", "  def first!: () -> ::Parcel?\n"), report).first
    refute certify(text.sub("  def first: () -> ::Parcel?\n", "  def first: () -> ::Parcel\n"), report).first
    refute certify(text.sub("           | (::Integer) -> ::Array[::Parcel]\n", ""), report).first
    refute certify(text.sub("  def destroy_all: () -> ::Array[::Parcel]\n", "  def destroy_all: () -> untyped\n"), report).first
    refute certify(text.sub("  def not: (::Parcel::query_attributes) -> ::Parcel::_Query\n", "  def not: (untyped) -> ::Parcel::_Query\n"), report).first
  end

  # A relation that a contract before names is the last value of every
  # typed key, and of no loose one.
  def test_the_relation_of_each_typed_key_is_accepted_and_not_left_out
    text, report = output(relation: "::ActiveRecord::_Subquery")
    assert_equal [true, ""], certify(text, report)
    refute certify(text.sub(" | ::ActiveRecord::_Subquery, ?label", ", ?label"), report).first
    refute certify(text.sub("?weight: untyped", "?weight: untyped | ::ActiveRecord::_Subquery"), report).first
  end

  # A model with many columns: one theorem holds its whole record.
  def test_many_columns_are_accepted
    columns = (1..60).to_h { ["column_#{_1}", "::Integer?"] }
    assert_equal [true, ""], certify(*output(columns))
  end
end

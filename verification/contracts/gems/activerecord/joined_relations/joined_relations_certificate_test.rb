# frozen_string_literal: true

# Holds the certificate of the joins contract to what it is for: Lean
# accepts the overloads the contract writes, and refuses a left join that
# keeps the query, an association left out, a join by SQL left out, and
# includes that answers untyped, also for a model with many associations.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require "json"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "joined_relations"

class JoinedRelationsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  RULE = Contracts::JoinedRelations
  SEEN = RULE::SEEN.transform_keys(&:to_s).merge(RULE::COLLECTION_QUERIES.to_h { [_1.to_s, true] })

  def sheet(name, model)
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\nend").first
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("id", write: "::Integer?", where: "::Integer?", pluck: "::Integer?")
      sheet.found(collection: true, left_arms: [])
    end
  end

  # What the contract writes for the associations, as the stage writes
  # it, and the report it notes.
  def output(names = %w[shelf])
    associations = names.map { { name: _1, target: "Shelf", type: "::Shelf?" } } + [{ name: "stamps" }]
    parcel = sheet("Parcel", { table: "parcels", columns: [{ name: "id", type: "::Integer?" }], associations: })
    shelf = sheet("Shelf", { table: "shelves", columns: [{ name: "id", type: "::Integer?" }], associations: [] })
    _, report = written("joined_relations", models: [parcel, shelf], sources: {}, seen: SEEN)
    text = %w[Parcel Shelf].zip([parcel, shelf]).map do |name, written|
      "class ::#{name}\n#{written.members(:model)}end\n" \
        "interface ::#{name}::_Rows\n#{written.members(:collection)}end\n" \
        "interface ::#{name}::_Query\n#{written.members(:relation)}end\n"
    end.join
    [text, { models: JSON.parse(JSON.generate(report.fetch(:models))) }]
  end

  def certify(text, report) = certified("joined_relations", report:, signatures: text)

  def test_the_written_overloads_are_accepted_and_each_change_is_refused
    text, report = output
    assert_certificate(
      "an overload changed: left_joins that gives the relation" => ["  def left_joins: (:shelf) -> ::Parcel::_Left\n", "  def left_joins: (:shelf) -> ::Parcel::_Query\n"],
      "an overload left out: joins of an association with no type" => ["  def self.joins: (:shelf) -> ::Parcel::_Query\n              | ((:stamps)) -> ::Parcel::_Query\n", "  def self.joins: (:shelf) -> ::Parcel::_Query\n"],
      "an overload left out: joins of a String" => ["              | (::String, *untyped) -> ::Parcel::_Query\n", ""],
      "an overload changed: includes that gives untyped" => ["  def includes: ((:shelf)) -> ::Parcel::_Query\n", "  def includes: ((:shelf)) -> untyped\n"]
    ) { |*change| certify(change.empty? ? text : text.sub(*change), report) }
  end

  # A model with many associations: one theorem holds each method's
  # whole list.
  def test_many_associations_are_accepted
    assert_equal [true, ""], certify(*output((1..60).map { "shelf_#{_1}" }))
  end
end

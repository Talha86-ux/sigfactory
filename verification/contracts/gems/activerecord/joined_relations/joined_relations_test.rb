# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: joins by name
# on the class, the relation, and the collection, the relation after a
# left join where the other table's id may be nil, includes, and the
# collection's other query methods, each where the conformance saw it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "joined_relations"

class JoinedRelationsTest < Minitest::Test
  include Contracts::ContractCase

  RULE = Contracts::JoinedRelations
  SEEN = RULE::SEEN.transform_keys(&:to_s).merge(RULE::COLLECTION_QUERIES.to_h { [_1.to_s, true] })

  def sheet(name, model, body = "")
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("id", write: "::Integer?", where: "::Integer?", pluck: "::Integer?")
      sheet.found(collection: true, left_arms: [])
    end
  end

  def models(body = "")
    parcel = { table: "parcels", columns: [{ name: "id", type: "::Integer?" }],
      associations: [{ name: "shelf", target: "Shelf", type: "::Shelf?" }, { name: "stamps" }] }
    shelf = { table: "conformance_shelves", columns: [{ name: "id", type: "::Integer?" }], associations: [] }
    [sheet("Parcel", parcel, body), sheet("Shelf", shelf)]
  end

  def test_a_left_join_of_the_other_table_gives_its_id_or_nil
    model = { associations: [{ name: "shelf", target: "Shelf" }], columns: [] }
    others = { "Shelf" => { table: "conformance_shelves", columns: [{ name: "id", type: "::Integer" }] } }
    assert_equal [["shelf", "(\"conformance_shelves.id\") -> ::Array[(::Integer)?]"]], RULE.left_pluck_arms(model, others)
    text = RULE.join_methods(["shelf"], "::Parcel", true)
    assert_includes text, "def joins: (:shelf) -> ::Parcel::_Query"
    assert_includes text, "def left_joins: (:shelf) -> ::Parcel::_Left"
    assert_includes text, "| (::String, *untyped) -> ::Parcel::_Query"
  end

  def test_the_members_go_on_the_class_the_relation_the_collection_and_the_left_join
    parcel, shelf = models
    text, report = written("joined_relations", models: [parcel, shelf], sources: {}, seen: SEEN)
    assert_equal "", text
    assert_includes parcel.members(:model), "  def self.joins: (:shelf) -> ::Parcel::_Query\n"
    assert_includes parcel.members(:relation), "  def left_joins: (:shelf) -> ::Parcel::_Left\n              | ((:stamps)) -> untyped\n"
    assert_includes parcel.members(:relation), "  def includes: ((:shelf)) -> ::Parcel::_Query\n"
    assert_includes parcel.members(:relation), "  def distinct: (?boolish) -> self\n"
    assert_includes parcel.members(:left), "  def distinct: (?boolish) -> self\n"
    assert_includes parcel.members(:collection), "  def joins: (:shelf) -> ::Parcel::_Query\n"
    assert_includes parcel.members(:collection), "  def group: #{PortableApplication::UNTYPED}\n"
    assert_equal [["shelf", "(\"conformance_shelves.id\") -> ::Array[::Integer?]"]], parcel.facts.fetch(:left_arms)
    assert_empty shelf.facts.fetch(:left_arms)
    row = report.fetch(:models).first
    assert_equal({ names: %w[shelf], others: %w[stamps], associations: %w[shelf], left: true, class_joins: true }, row.slice(:names, :others, :associations, :left, :class_joins))
  end

  # A collection takes only the query methods the conformance saw on it,
  # and a class that defines joins keeps its own.
  def test_a_collection_takes_only_the_query_methods_the_conformance_saw
    parcel, shelf = models("def self.joins(*) = super")
    written("joined_relations", models: [parcel, shelf], sources: {}, seen: SEEN.merge("left_joins" => false, "reselect" => false))
    refute_includes parcel.members(:model), "def self.joins:"
    refute_includes parcel.members(:collection), "def joins:"
    refute_includes parcel.members(:collection), "def reselect:"
    assert_includes parcel.members(:collection), "  def reorder: #{PortableApplication::UNTYPED}\n"
  end

  def test_the_members_stand_only_on_what_the_conformance_saw
    assert_raises(RuntimeError) { written("joined_relations", models: models, sources: {}, seen: SEEN.merge("orphan_pluck" => false)) }
  end
end

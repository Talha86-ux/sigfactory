# frozen_string_literal: true

# What the contract puts on the sheets of made-up models: pluck of one
# column, of each ordered pair, and of three or more on the class, the
# relation, the collection, and the left-joined relation, with the
# class's own pluck kept.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "column_plucks"

class ColumnPlucksTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::ColumnPlucks::SEEN.transform_keys(&:to_s)
  LEFT = [["shelf", "(\"shelves.id\") -> ::Array[::Integer?]"]].freeze

  def sheet(body = "", left: [])
    klass = PortableSchema.parse("class Parcel < ApplicationRecord\n#{body}\nend").first
    model = { table: "parcels", blocked: [], columns: [{ name: "label", type: "::String" }, { name: "note", type: "::String?" }, { name: "weight" }],
      associations: [] }
    PortableModelSheet.new("Parcel", model, klass).tap do |sheet|
      sheet.key("label", write: "::String", where: "::String", pluck: "::String")
      sheet.key("note", write: "::String?", where: "::String?", pluck: "::String?")
      sheet.found(collection: true, left_arms: left)
    end
  end

  def test_two_columns_keep_their_order_and_a_repeated_column
    arms = Contracts::ColumnPlucks.pluck_arms({ "label" => "::String", "note" => "::String?" })
    assert_includes arms, "(:label) -> ::Array[::String]"
    assert_includes arms, "(:label, :note) -> ::Array[[(::String), (::String?)]]"
    assert_includes arms, "(:note, :label) -> ::Array[[(::String?), (::String)]]"
    assert_includes arms, "(:label, :label) -> ::Array[[(::String), (::String)]]"
    assert_includes arms, "((:label | :note), (:label | :note), (:label | :note), *(:label | :note)) -> ::Array[::Array[untyped]]"
    assert_equal %w[label note], Contracts::ColumnPlucks.pluck_pair({ "label" => "::String", "note" => "::String?" })
    assert_empty Contracts::ColumnPlucks.pluck_arms({})
  end

  def test_the_members_go_on_the_class_the_relation_the_collection_and_the_left_join
    parcel = sheet(left: LEFT)
    text, report = written("column_plucks", models: [parcel], sources: {}, seen: SEEN)
    assert_equal "", text
    assert_includes parcel.members(:model), "  def self.pluck: (:label) -> ::Array[::String]\n"
    assert_includes parcel.members(:model), "(:weight) -> ::Array[untyped]"
    assert_includes parcel.members(:relation), "  def pluck: (:label) -> ::Array[::String]\n"
    assert_includes parcel.members(:collection), "  def pluck: (:label) -> ::Array[::String]\n"
    assert_includes parcel.members(:left), "  def pluck: (\"shelves.id\") -> ::Array[::Integer?]\n    | (:label) -> ::Array[::String]\n"
    row = report.fetch(:models).first
    assert_equal({ "label" => "::String", "note" => "::String?", "weight" => "untyped" }, row.fetch(:rows))
    assert row.fetch(:class_pluck)
  end

  # A class that defines pluck on itself keeps its own, and a model with
  # no left join gets no left pluck.
  def test_a_class_keeps_its_own_pluck
    parcel = sheet("def self.pluck(*) = super")
    _, report = written("column_plucks", models: [parcel], sources: {}, seen: SEEN)
    refute_includes parcel.members(:model), "def self.pluck:"
    refute_includes parcel.members(:left), "def pluck:"
    refute report.fetch(:models).first.fetch(:class_pluck)
  end

  def test_the_members_stand_only_on_what_the_conformance_saw
    assert_raises(RuntimeError) { written("column_plucks", models: [sheet], sources: {}, seen: SEEN.merge("flipped" => false)) }
  end
end

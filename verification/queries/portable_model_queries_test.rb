# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_model_queries"

class PortableModelQueriesTest < Minitest::Test
  def test_two_column_pluck_keeps_order_and_a_repeated_column
    types = { "label" => "::String", "note" => "::String?" }
    arms = PortableModelQueries.pluck_arms(types)
    assert_includes arms, "(:label) -> ::Array[::String]"
    assert_includes arms, "(:label, :note) -> ::Array[[(::String), (::String?)]]"
    assert_includes arms, "(:note, :label) -> ::Array[[(::String?), (::String)]]"
    assert_includes arms, "(:label, :label) -> ::Array[[(::String), (::String)]]"
    assert_includes arms, "((:label | :note), (:label | :note), (:label | :note), *(:label | :note)) -> ::Array[::Array[untyped]]"
    assert_equal [types.keys.first, "note"], PortableModelQueries.pluck_pair(types)
  end

  def test_left_join_pluck_of_the_other_table_is_optional
    model = { associations: [{ name: "shelf", target: "Shelf" }], columns: [] }
    models = { "Shelf" => { table: "conformance_shelves", columns: [{ name: "id", type: "::Integer?" }] } }
    assert_equal [["shelf", "(\"conformance_shelves.id\") -> ::Array[::Integer?]"]],
      PortableModelQueries.left_pluck_arms(model, models)
    text = PortableModelQueries.join_methods(["shelf"], "::Parcel", true)
    assert_includes text, "def joins: (:shelf) -> ::Parcel::_Query"
    assert_includes text, "def left_joins: (:shelf) -> ::Parcel::_Left"
    assert_includes text, "| (::String, *untyped) -> ::Parcel::_Query"
  end

  # A collection gets the class's joins and the query methods the class
  # answers untyped, each only where the conformance saw it on a collection.
  def test_a_collection_takes_only_the_query_methods_the_conformance_saw
    body = Prism.parse("class Parcel < ApplicationRecord\nend\n").value.statements.body.first
    model = { associations: [{ name: "shelf", target: "Shelf", type: "::Shelf?" }], columns: [] }
    models = { "Shelf" => { table: "conformance_shelves", columns: [{ name: "id", type: "::Integer?" }] } }
    seen = PortableModelQueries::COLLECTION_QUERIES.to_h { [_1.to_s, true] }
    collection = lambda do |queries|
      sheet = PortableModelSheet.new("Parcel", model, body)
      survey = PortableModelQueries::Survey.new(observation: { "joins" => true, "collection_queries" => queries }, models:)
      PortableModelQueries.joins(sheet, survey)
      sheet.members(:collection)
    end
    all = collection.(seen)
    assert_includes all, "  def joins: (:shelf) -> ::Parcel::_Query\n"
    assert_includes all, "  def left_outer_joins: (:shelf) -> ::Parcel::_Left\n"
    assert_includes all, "  def group: #{PortableApplication::UNTYPED}\n"
    assert_includes all, "  def includes: #{PortableApplication::UNTYPED}\n"
    partial = collection.(seen.merge("left_joins" => false, "reselect" => false))
    refute_includes partial, "def joins:"
    refute_includes partial, "def reselect:"
    assert_includes partial, "  def reorder: #{PortableApplication::UNTYPED}\n"
    assert_equal "", collection.({})
  end

  def test_where_adds_a_range_and_a_set_for_a_scalar_and_not_for_an_association
    assert_equal "::Integer? | ::Array[::Integer?] | ::Set[::Integer?] | ::Range[(::Integer | nil)]",
      PortableModelQueries.where_column("::Integer?", true)
    assert_equal "::Keeper? | ::Array[::Keeper?]", PortableModelQueries.where_column("::Keeper?", false)
    assert_equal "::Keeper? | ::Array[::Keeper?] | ::Set[::Keeper?]",
      PortableModelQueries.where_association("::Keeper?", true)
    assert_equal "::String | ::Integer | nil | ::Array[::String | ::Integer | nil]",
      PortableModelQueries.where_column("::String | ::Integer | nil", true)
  end

  def test_uses_supported_columns_and_only_resolved_belongs_to_targets
    model = {
      columns: [{ name: "id", type: "::Integer?" }, { name: "seen_at", kind: :datetime, reason: "unsupported storage" },
                { name: "custom", kind: :datetime, reason: "explicit model definition" }],
      associations: [{ kind: :belongs_to, name: "keeper", type: "::Keeper?" }, { kind: :has_many, name: "items", type: "::Item::_Rows" }]
    }
    assert_equal({ "id" => "::Integer?", "seen_at" => "::Time | ::ActiveSupport::TimeWithZone | ::String | nil", "keeper" => "::Keeper?" },
      PortableModelQueries.attributes(model))
  end

  def test_limits_scope_lambdas_to_literal_target_columns
    edge = { kind: :has_many, name: "parcels", target: "Parcel", line: 1 }
    call = PortableSchema.parse("has_many :parcels, -> { order(:label) }, dependent: :destroy").first
    assert_equal ["label"], PortableModelQueries.association_contract(edge, call, ["label"]).fetch(:order)
    assert_nil PortableModelQueries.association_contract(edge, call, ["id"])
    dynamic = PortableSchema.parse("has_many :parcels, -> { order(pref) }").first
    assert_nil PortableModelQueries.association_contract(edge, dynamic, ["label"])
  end

  def test_records_literal_through_and_polymorphic_declaration_shapes
    through = PortableSchema.parse("has_many :parcels, through: :orders").first
    polymorphic = PortableSchema.parse("has_many :comments, as: :commentable").first
    dynamic = PortableSchema.parse("has_many :parcels, through: other_scope").first
    assert_equal [:has_many, "parcels", "through: :orders", true],
      PortableModelQueries.association_declaration(through).values_at(:kind, :name, :options, :declaration_only)
    assert_equal "as: :commentable", PortableModelQueries.association_declaration(polymorphic).fetch(:options)
    assert_nil PortableModelQueries.association_declaration(dynamic)
  end

  def test_factory_requires_the_same_local_record_and_a_known_child_collection
    source = <<~RUBY
      class Room < ApplicationRecord
        def self.open
          room = Room.create!(slug: next_slug)
          room.rounds.create!(number: 1)
          room
        end
      end
    RUBY
    scan = ->(ruby, children) { PortableRecordFactories.scan(PortableSchema.parse(ruby).first, "Room", ["slug"], children) }
    child = { "rounds" => ["number"] }
    assert_equal ["open"], scan.call(source, child).map { _1.fetch(:name) }
    assert_empty scan.call(source.sub("    room\n", "    room.rounds\n"), child)
    assert_empty scan.call(source, {})
  end

  def test_string_builder_rejects_sampling_an_empty_range
    source = <<~RUBY
      class Room < ApplicationRecord
        def self.new_slug
          letters = ("a".."z").to_a
          groups = (1..3).map { (1..3).map { letters.sample }.join }
          groups.join("-")
        end
      end
    RUBY
    model = PortableSchema.parse(source).first
    assert_equal ["new_slug"], PortableStringBuilders.scan(model).map { _1.fetch(:name) }
    changed = PortableSchema.parse(source.sub('"a".."z"', '"z".."a"')).first
    assert_empty PortableStringBuilders.scan(changed)
  end

  def test_a_scope_lambda_runs_on_the_model_the_declaration_names
    models = { "Vote" => { table: "votes", stem: "vote" }, "Story" => { table: "stories", stem: "story" },
               "Hat" => { table: "hats", stem: "hat" } }
    target = lambda do |line|
      call = Prism.parse(line).value.statements.body.first
      PortableModelQueries.scope_target(call, models)
    end
    assert_equal "Vote", target.('has_many :votes, -> { where(comment_id: nil) }, dependent: :destroy')
    assert_equal "Story", target.('has_many :voted_stories, -> { where(x: 1) }, through: :votes, source: :story')
    assert_equal "Hat", target.('has_many :wearable_hats, -> { where(doffed_at: nil) }, class_name: "Hat"')
    assert_nil target.('has_many :votes, ->(user) { where(user:) }')
    assert_nil target.('has_many :votes')
    assert_nil target.('has_many :ballots, -> { where(x: 1) }')
    assert_nil target.('belongs_to :item, -> { where(x: 1) }, polymorphic: true')
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_model_queries"

class PortableModelQueriesTest < Minitest::Test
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
end

# frozen_string_literal: true

# What the contract puts on the sheets of a made-up parcel model: each
# NOT NULL column of a kind its conformance saw gets a stored type with
# no nil; a column that may hold NULL, one the model normalizes, one of
# another kind, and one whose pluck a stage wrote otherwise get none;
# nothing is put on a sheet when no conformance ran; and the pluck
# contract (column_plucks) writes the stored type into the pluck of the
# class and of a relation, while a collection keeps the nil.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "plucked_columns"
require_relative "../../../../queries/portable_model_sheet"
require_relative "../column_plucks/column_plucks"

class PluckedColumnsTest < Minitest::Test
  include Contracts::ContractCase

  TIME = "(::Time | ::ActiveSupport::TimeWithZone | nil)"
  ALL = %w[integer bigint string text boolean datetime].freeze

  def sheet
    klass = PortableSchema.parse("class Parcel\nend").first
    columns = [
      { name: "label", kind: :string, type: "::String?", required: true, normalization: nil },
      { name: "sent_at", kind: :datetime, codec: :datetime, type: TIME, required: true, normalization: nil },
      { name: "note", kind: :text, type: "::String?", required: false, normalization: nil },
      { name: "code", kind: :string, type: "::String?", required: true, normalization: "strip" },
      { name: "price", kind: :decimal, type: "::BigDecimal?", required: true, normalization: nil },
      # A stage before wrote its pluck with another type.
      { name: "status", kind: :string, type: "::String?", required: true, normalization: nil }
    ]
    PortableModelSheet.new("Parcel", { columns:, blocked: [], associations: [] }, klass).tap do |parcel|
      columns.each { parcel.key(_1.fetch(:name), pluck: _1.fetch(:type)) }
      parcel.key("status", pluck: "(\"open\" | \"shut\")?")
    end
  end

  def written_on(parcel, kinds: ALL, parts: [:datetime]) = written("plucked_columns", models: [parcel], sources: {}, parts:, seen: { kinds: })

  def test_each_not_null_column_of_a_seen_kind_plucks_a_value
    parcel = sheet
    text, report = written_on(parcel)
    assert_equal "", text
    assert_equal({ "label" => "::String", "sent_at" => "(::Time | ::ActiveSupport::TimeWithZone)" }, parcel.stored)
    assert_equal "::String?", parcel.pluck.fetch("label")
    assert_equal [{ model: "Parcel", column: "label", kind: :string }, { model: "Parcel", column: "sent_at", kind: :datetime }], report.fetch(:columns)
    assert report[:written]
  end

  def test_a_lock_whose_datetime_codec_reads_otherwise_keeps_the_other_kinds
    parcel = sheet
    written_on(parcel, parts: [])
    assert_equal %w[label], parcel.stored.keys
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet
    _, report = written("plucked_columns", models: [parcel], sources: {})
    assert_empty parcel.stored
    assert_equal "no conformance ran", report.fetch(:unresolved)
  end

  def test_the_pluck_contract_writes_the_stored_type_for_the_class_and_a_relation_and_not_a_collection
    parcel = sheet
    written_on(parcel)
    parcel.found(left_arms: [], collection: true)
    Contracts::ColumnPlucks.plucks(parcel)
    assert_includes parcel.members(:model), "(:label) -> ::Array[::String]"
    assert_includes parcel.members(:relation), "(:label) -> ::Array[::String]"
    assert_includes parcel.members(:relation), "(:note) -> ::Array[::String?]"
    assert_includes parcel.members(:collection), "(:label) -> ::Array[::String?]"
  end
end

# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: a direct
# alias of a text column becomes a key of each table with the column's
# types and gets the declaration, a reader, and a writer; an alias of an
# alias, a name the class defines, and a name a record answers already
# get nothing; and nothing is put on a sheet when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "attribute_aliases"
require_relative "../../../../queries/portable_model_sheet"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class AttributeAliasesTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(body, name: "Parcel")
    klass = PortableSchema.parse("class #{name}\n#{body}\nend").first
    model = { columns: [{ name: "note", type: "::String?", kind: :text }, { name: "weight", type: "::Integer?", kind: :integer }],
      blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("note", write: "::String? | ::Symbol", where: "::String? | ::Symbol", pluck: "::String?")
      sheet.key("weight", write: "::Integer?", where: "::Integer?", pluck: "::Integer?")
    end
  end

  def written_on(*sheets, seen: { reserved: %w[class] }) = written("attribute_aliases", models: sheets, sources: {}, seen:)

  def test_a_direct_alias_takes_the_types_of_its_column
    parcel = sheet("alias_attribute :remark, :note\nalias_attribute :other, :remark")
    text, report = written_on(parcel)
    assert_equal "", text
    assert_equal({ "note" => "::String? | ::Symbol", "weight" => "::Integer?", "remark" => "::String? | ::Symbol" }, parcel.write)
    assert_equal "::String? | ::Symbol", parcel.where.fetch("remark")
    assert_equal "::String?", parcel.pluck.fetch("remark")
    assert_equal "  def self.alias_attribute: (:remark, :note) -> void\n  def remark: () -> ::String?\n  def remark=: (::String?) -> void\n", parcel.members(:model)
    assert_equal [{ name: "remark", column: "note", line: 2 }], parcel.facts.fetch(:aliases)
    assert report.fetch(:written)
    assert_equal [{ name: "Parcel", aliases: [{ name: "remark", column: "note", line: 2 }] }], report.fetch(:models)
  end

  def test_a_shadowed_a_reserved_and_a_non_string_alias_get_nothing
    sheets = [sheet("alias_attribute :remark, :note\n  def remark=(value); end"), sheet("alias_attribute :class, :note"),
      sheet("alias_attribute :note, :remark"), sheet("alias_attribute :mass, :weight"),
      sheet("alias_attribute :remark, :note\nalias_attribute :remark, :note")]
    _, report = written_on(*sheets)
    sheets.each do |parcel|
      assert_equal %w[note weight], parcel.write.keys
      assert_equal "", parcel.members(:model)
      assert_empty parcel.facts.fetch(:aliases)
    end
    refute report[:written]
    assert_empty report.fetch(:models)
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet("alias_attribute :remark, :note")
    _, report = written("attribute_aliases", models: [parcel], sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    assert_equal %w[note weight], parcel.write.keys
    assert_equal 2, parcel.entries
  end

  def test_the_checker_takes_the_alias_as_the_column_and_refuses_another_type
    signatures = <<~RBS
      class ::Parcel
        type create_attributes = { ?note: ::String? | ::Symbol, ?remark: ::String? | ::Symbol }
        def remark: () -> ::String?
        def remark=: (::String?) -> void
      end
      interface ::Parcel::_Query
        def where: ({ ?note: ::String?, ?remark: ::String? }) -> ::Parcel::_Query
        def pluck: (:note) -> ::Array[::String?]
                 | (:remark) -> ::Array[::String?]
      end
    RBS
    report = { written: true, models: [{ name: "Parcel", aliases: [{ name: "remark", column: "note" }] }] }
    assert_equal 2, Contracts::AttributeAliases.probe(signatures, report)
  end
end

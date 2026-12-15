# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: `[]`
# gets one overload per column in `sheet.pluck` and per stored column
# whose reader the model overrides, plus the untyped fallback, and each
# such stored column gets a writer unless already written or overridden;
# a model that defines `def []` gets nothing.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "attribute_index"
require_relative "../../../../queries/portable_model_sheet"

class AttributeIndexTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(body, name: "Parcel", columns: nil, writers: [])
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    columns ||= [
      { name: "label", type: "::String?", kind: :string },
      { name: "marks_count", kind: :integer, reason: "explicit model definition" }
    ]
    model = { columns:, blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("label", write: "::String?", where: "::String?", pluck: "::String?")
      sheet.found(writers:)
    end
  end

  def test_index_emits_pluck_columns_stored_writer_and_untyped_fallback
    parcel = sheet("def marks_count = -1")
    text, report = written("attribute_index", models: [parcel], sources: {})
    assert_equal "", text
    expected = "  def marks_count=: (::Integer?) -> (::Integer?)\n" \
      "  def []: (:label) -> (::String?)\n" \
      "    | (:marks_count) -> (::Integer?)\n" \
      "    | (::Symbol | ::String) -> untyped\n"
    assert_equal expected, parcel.members(:model)
    assert report.fetch(:written)
    assert_equal [{ name: "Parcel", columns: [["label", "::String?"], ["marks_count", "::Integer?"]] }], report.fetch(:models)
  end

  def test_overridden_index_gets_nothing_and_existing_writer_is_not_duplicated
    custom = sheet("def [](key) = super")
    written_already = sheet("def marks_count = -1", writers: %w[marks_count])
    _, report = written("attribute_index", models: [custom, written_already], sources: {})
    assert_equal "", custom.members(:model)
    refute_includes written_already.members(:model), "def marks_count=:"
    assert_includes written_already.members(:model), "def []: (:label) -> (::String?)"
    assert_equal ["Parcel"], report.fetch(:models).map { _1.fetch(:name) }
  end
end

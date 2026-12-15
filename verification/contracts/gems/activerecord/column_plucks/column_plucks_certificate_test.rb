# frozen_string_literal: true

# Holds the certificate of the pluck contract to what it is for: Lean
# accepts the overloads the contract writes, and refuses a pair left out,
# a pair with its types swapped, a column's type changed, and the untyped
# row narrowed, also for a column with a long type. Each case runs
# `certify` and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require "json"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_sheet"
require_relative "column_plucks"

class ColumnPlucksCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::ColumnPlucks::SEEN.transform_keys(&:to_s)
  COLUMNS = { "label" => "::String", "note" => "::String?" }.freeze

  def sheet(columns)
    klass = PortableSchema.parse("class Parcel < ApplicationRecord\nend").first
    model = { table: "parcels", blocked: [], columns: columns.map { |name, type| { name:, type: } }, associations: [] }
    PortableModelSheet.new("Parcel", model, klass).tap do |sheet|
      columns.each { |key, type| sheet.key(key, write: type, where: type, pluck: type) }
      sheet.found(collection: true, left_arms: [])
    end
  end

  # What the contract writes for the columns, as the stage writes it, and
  # the report it notes.
  def output(columns = COLUMNS)
    parcel = sheet(columns)
    _, report = written("column_plucks", models: [parcel], sources: {}, seen: SEEN)
    text = "class ::Parcel\n#{parcel.members(:model)}end\n" \
      "interface ::Parcel::_Rows\n#{parcel.members(:collection)}end\n" \
      "interface ::Parcel::_Query\n#{parcel.members(:relation)}end\n"
    [text, { models: JSON.parse(JSON.generate(report.fetch(:models))) }]
  end

  def certify(text, report) = certified("column_plucks", report:, signatures: text)

  def test_the_written_overloads_are_accepted_and_each_change_is_refused
    text, report = output
    assert_certificate(
      "a pair left out" => ["\n    | (:note, :label) -> ::Array[[(::String?), (::String)]]", ""],
      "a pair changed: its types in another order" => ["(:note, :label) -> ::Array[[(::String?), (::String)]]", "(:note, :label) -> ::Array[[(::String), (::String?)]]"],
      "a pair changed: one column that gives nil" => ["(:label) -> ::Array[::String]", "(:label) -> ::Array[::String?]"],
      "a pair changed: a rest argument of one column" => ["*(:label | :note)) -> ::Array[::Array[untyped]]", "*(:label)) -> ::Array[::Array[untyped]]"]
    ) { |*change| certify(change.empty? ? text : text.sub(*change), report) }
  end

  # A column with a long type: one theorem holds its whole text.
  def test_a_long_type_is_accepted
    long = "::Hash[::String, ::Array[#{(['::Integer'] * 12).join(' | ')} | ::Float | ::Rational | nil]]"
    assert_operator long.size, :>=, 100
    assert_equal [true, ""], certify(*output(COLUMNS.merge("payload" => long)))
  end
end

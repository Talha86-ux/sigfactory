# frozen_string_literal: true

require "minitest/autorun"
require "prism"
require_relative "../../../contracts"
require_relative "../../../../queries/portable_model_sheet"
require_relative "column_writers"

class ColumnWritersTest < Minitest::Test
  def run_with(sheets, observed: { "writer" => true })
    run = Struct.new(:models, :files, :report, :text, :folder, :lock, :cache, :root, :checked, keyword_init: true)
      .new(models: sheets, files: {}, report: {}, text: "", folder: nil, lock: "", cache: nil, root: "", checked: nil)
    page = Contracts::Page.new(Contracts::ColumnWriters, run)
    page.define_singleton_method(:sources) { {} }
    page.define_singleton_method(:observed) { |**_| observed }
    Contracts::ColumnWriters.write(page)
    page.result
  end

  def sheet_for(name, body, columns:, write:, class_construct: true, booted_writers: nil, enums: [], aliases: [])
    klass = Prism.parse("class #{name}\n#{body}\nend").value.statements.body.first
    model = { owner: name, columns: columns }
    model[:booted_writers] = booted_writers unless booted_writers.nil?
    sheet = PortableModelSheet.new(name, model, klass)
    sheet.write.replace(write)
    sheet.found(class_construct:, enums:, aliases:)
    sheet
  end

  def test_writes_column_writers_under_class_construct_and_skips_own_enum_and_alias
    sheet = sheet_for("Parcel", "def code=(v); @code = v; end",
      columns: [
        { name: "id", kind: :integer, type: "::Integer?" },
        { name: "label", kind: :string, type: "::String?" },
        { name: "code", kind: :string, type: "::String?" },
        { name: "status", kind: :integer, type: "::Integer?" },
        { name: "notes", kind: :string, type: "::String?" },
        { name: "weight", kind: :float, type: nil }
      ],
      write: {
        "id" => "::Integer?",
        "label" => "::String? | ::Symbol",
        "code" => "::String?",
        "status" => "::String | ::Symbol | ::Integer | nil",
        "notes" => "::String?"
      },
      class_construct: true,
      enums: [{ name: "status" }],
      aliases: [{ name: "notes" }])

    _, report = run_with([sheet])
    members = sheet.members(:model)

    assert_includes members, "  def id=: (::Integer?) -> (::Integer?)\n"
    assert_includes members, "  def label=: (::String? | ::Symbol) -> (::String? | ::Symbol)\n"
    refute_includes members, "  def code=:"
    refute_includes members, "  def status=:"
    refute_includes members, "  def notes=:"
    refute_includes members, "  def weight=:"
    assert_equal %w[id label], sheet.facts.fetch(:writers)
    assert_equal false, sheet.facts.fetch(:writers_booted)
    assert_equal 1, report.fetch(:models).size
  end

  def test_uses_booted_writers_when_class_construct_is_false_and_skips_when_unguarded
    booted_sheet = sheet_for("Stamp", "",
      columns: [
        { name: "id", kind: :integer, type: "::Integer?" },
        { name: "title", kind: :string, type: "::String?" }
      ],
      write: { "id" => "::Integer?", "title" => "::String?" },
      class_construct: false,
      booted_writers: ["title="])

    unguarded_sheet = sheet_for("Shelf", "",
      columns: [{ name: "id", kind: :integer, type: "::Integer?" }],
      write: { "id" => "::Integer?" },
      class_construct: false)

    _, report = run_with([booted_sheet, unguarded_sheet])

    assert_includes booted_sheet.members(:model), "  def id=: (::Integer?) -> (::Integer?)\n"
    refute_includes booted_sheet.members(:model), "  def title=:"
    assert_equal ["id"], booted_sheet.facts.fetch(:writers)
    assert_equal true, booted_sheet.facts.fetch(:writers_booted)

    assert_equal "", unguarded_sheet.members(:model)
    assert_equal [], unguarded_sheet.facts.fetch(:writers)
    assert_equal false, unguarded_sheet.facts.fetch(:writers_booted)
    assert_equal ["Stamp"], report.fetch(:models).map { _1.fetch(:name) }
  end
end

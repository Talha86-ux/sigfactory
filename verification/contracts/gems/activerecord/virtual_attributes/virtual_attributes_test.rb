# frozen_string_literal: true

# What the contract puts on the sheets of a made-up parcel model: an
# attribute of a seen kind that names no column gets a reader and a
# writer, with a default too; a column, an association, a name the class
# defines, one another macro names, one declared twice, one of an unseen
# kind, one with another option, and one a record answers already get
# nothing; and nothing is put on a sheet when no conformance ran. The
# probe of the examples runs on the written signatures.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "virtual_attributes"
require_relative "../../../../queries/portable_model_sheet"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class VirtualAttributesTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = { kinds: %w[integer string boolean], reserved: %w[class save] }.freeze

  def sheet(body, name: "Parcel")
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    # The schema reader blocks every name a macro declares, the
    # attribute's own name too, as the pipeline's model rows hold it.
    row = PortableSchema.model(name, "app/models/parcel.rb", klass, { "parcels" => { "note" => { kind: :text } } })
    model = { columns: [{ name: "note", type: "::String?", kind: :text }], blocked: row.fetch(:blocked), associations: [{ name: "stamp" }] }
    PortableModelSheet.new(name, model, klass)
  end

  def written_on(*sheets, seen: SEEN) = written("virtual_attributes", models: sheets, sources: {}, seen:)

  def test_an_attribute_with_no_column_gets_a_reader_and_a_writer
    parcel = sheet("attribute :tally, :integer\nattribute :sealed, :boolean, default: false")
    text, report = written_on(parcel)
    assert_equal "", text
    assert_equal "  def tally: () -> ::Integer?\n  def tally=: (::Integer?) -> void\n" \
                 "  def sealed: () -> bool?\n  def sealed=: (bool?) -> void\n", parcel.members(:model)
    assert_equal [{ name: "Parcel", attributes: [{ name: "tally", kind: "integer", line: 2 }, { name: "sealed", kind: "boolean", line: 3 }] }],
                 report.fetch(:models)
    assert report.fetch(:written)
  end

  def test_names_that_something_else_holds_get_nothing
    bodies = ["attribute :note, :string", "attribute :stamp, :string", "attribute :label, :string\n  def label = 1",
      "attribute :label, :string\n  normalizes :label, with: -> { _1 }", "attribute :label, :string\nattribute :label, :string",
      "attribute :label, :decimal", "attribute :label, :string, limit: 4", "attribute :save, :string",
      "attribute :label, :integer\n  def label=(value); end", "attribute :label, :string\nstore :data, accessors: [:label]"]
    bodies.each do |body|
      parcel = sheet(body)
      _, report = written_on(parcel)
      assert_equal "", parcel.members(:model), body
      assert_empty report.fetch(:models), body
    end
  end

  def test_a_kind_the_conformance_did_not_see_is_left_out
    parcel = sheet("attribute :tally, :integer\nattribute :remark, :string")
    written_on(parcel, seen: SEEN.merge(kinds: %w[string]))
    assert_equal "  def remark: () -> ::String?\n  def remark=: (::String?) -> void\n", parcel.members(:model)
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet("attribute :tally, :integer")
    _, report = written("virtual_attributes", models: [parcel], sources: {})
    assert_equal "", parcel.members(:model)
    assert_equal "no conformance ran", report.fetch(:unresolved)
  end

  def test_the_examples_hold_on_the_written_signatures
    report = { written: true, models: [{ name: "Parcel", attributes: [{ name: "tally", kind: "integer" }] }] }
    signature = "class ::Parcel\n  def tally: () -> ::Integer?\n  def tally=: (::Integer?) -> void\nend\n"
    assert_equal 2, Contracts::VirtualAttributes.probe(signature, report)
  end
end

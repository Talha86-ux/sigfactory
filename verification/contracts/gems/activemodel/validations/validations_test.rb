# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: the
# validations of a string column become overloads of `validates`, those
# that a module's `included do` adds count as the class's own, a call the
# contract does not type leaves the model with none, and nothing is put
# on a sheet when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "validations"
require_relative "../../../../queries/portable_model_sheet"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class ValidationsTest < Minitest::Test
  include Contracts::ContractCase

  COLUMNS = [{ name: "label", type: "::String?", kind: :string }, { name: "weight", type: "::Integer?", kind: :integer }].freeze

  def sheet(body, name: "Parcel")
    klass = PortableSchema.parse("class #{name}\n#{body}\nend").first
    PortableModelSheet.new(name, { columns: COLUMNS, blocked: [], associations: [] }, klass)
  end

  def written_on(*sheets, files: {}, text: "") = written("validations", models: sheets, sources: {}, seen: {}, files:, text:)

  def test_the_validations_of_a_string_column_become_overloads
    parcel = sheet("validates :label, presence: true, length: { maximum: 8 }\nvalidates :label, format: { with: CODE }")
    text, report = written_on(parcel, text: "::Parcel::CODE: ::Regexp\n")
    assert_equal "::Parcel::CODE: ::Regexp\n", text
    assert_equal "  def self.validates: (:label, presence: true, length: { maximum: ::Integer }) -> void\n" \
      "    | (:label, format: { with: ::Regexp }) -> void\n", parcel.members(:model)
    rows = [{ field: "label", options: %w[presence length], line: 2 }, { field: "label", options: %w[format], line: 3 }]
    assert_equal rows, parcel.facts.fetch(:validations)
    assert report.fetch(:written)
    assert_equal [{ name: "Parcel", validations: rows }], report.fetch(:models)
  end

  def test_a_validation_in_an_included_block_is_the_class_s_own
    files = { "app/models/concerns/stamped.rb" => "module Stamped\n  extend ActiveSupport::Concern\n  included do\n    validates :label, uniqueness: true\n  end\nend\n" }
    parcel = sheet("include Stamped")
    written_on(parcel, files:)
    assert_equal "  def self.validates: (:label, uniqueness: true) -> void\n", parcel.members(:model)
  end

  def test_a_call_the_contract_does_not_type_leaves_the_model_without_any
    [sheet("validates :label, presence: true\nvalidates :label, inclusion: { in: KINDS }"),
      sheet("validates :weight, presence: true"), sheet("validates :label, format: { with: UNKNOWN }"),
      sheet("validates :label, presence: true\ndef self.validates(*) = nil")].each do |parcel|
      _, report = written_on(parcel)
      assert_equal "", parcel.members(:model)
      assert_empty parcel.facts.fetch(:validations, [])
      assert_empty report.fetch(:models)
    end
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet("validates :label, presence: true")
    _, report = written("validations", models: [parcel], sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    assert_equal "", parcel.members(:model)
    assert_equal 0, parcel.entries
  end

  def test_the_checker_takes_the_validated_column_and_refuses_another
    signatures = "class ::Parcel\n  def self.validates: (:label, presence: true, length: { maximum: ::Integer }) -> void\nend\n"
    report = { written: true, models: [{ name: "Parcel", validations: [{ field: "label", options: %w[presence length] }] }] }
    assert_equal 1, Contracts::Validations.probe(signatures, report)
    two = signatures.sub(" -> void\n", " -> void\n    | (:code, uniqueness: true) -> void\n")
    report[:models].first[:validations] << { field: "code", options: %w[uniqueness] }
    assert_equal 1, Contracts::Validations.probe(two, report)
    same = two.sub("(:code, uniqueness: true)", "(:code, presence: true, length: { maximum: ::Integer })")
    report[:models].first[:validations][-1] = { field: "code", options: %w[presence length] }
    assert_equal 1, Contracts::Validations.probe(same, report)
  end
end

# frozen_string_literal: true

# What the contract puts on the relation sheets of made-up parcel models:
# each public class method gets an untyped member on `_Query`, while
# `new`, `private_class_method` names, and reserved relation methods get
# nothing; and nothing is put on a sheet when no conformance ran.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "relation_class_methods"
require_relative "../../../../queries/portable_model_sheet"

class RelationClassMethodsTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(body, name: "Parcel")
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    model = { columns: [{ name: "label", type: "::String?", kind: :string }], blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("label", write: "::String?", where: "::String?", pluck: "::String?")
    end
  end

  def written_on(*sheets, seen: { class_method: true, reserved_relation_methods: %w[where count] }) =
    written("relation_class_methods", models: sheets, sources: {}, seen:)

  def test_public_class_methods_are_added_and_hidden_or_reserved_ones_are_skipped
    parcel = sheet(<<~RUBY)
      def self.labelled = where.not(label: "")
      def self.ready? = exists?
      def self.where(*) = super
      def self.new(*) = super
      def self.secret = all
      private_class_method :secret
    RUBY
    text, report = written_on(parcel)
    assert_equal "", text
    expected = "  def labelled: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped\n" \
      "  def ready?: (*untyped, **untyped) ?{ (*untyped) -> untyped } -> untyped\n"
    assert_equal expected, parcel.members(:relation)
    assert report.fetch(:written)
    assert_equal [{ name: "Parcel", methods: %w[labelled ready?] }], report.fetch(:models)
  end

  def test_nothing_stands_on_a_sheet_when_no_conformance_ran
    parcel = sheet("def self.labelled = where.not(label: \"\")")
    _, report = written("relation_class_methods", models: [parcel], sources: {})
    assert_equal "no conformance ran", report.fetch(:unresolved)
    assert_equal "", parcel.members(:relation)
    assert_equal 1, parcel.entries
  end
end

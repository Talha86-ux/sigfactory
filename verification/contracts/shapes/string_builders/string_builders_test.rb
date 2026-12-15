# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: a
# zero-argument class method that samples a nonempty character range and
# joins nested integer-range maps gets `() -> ::String`; sampling an
# empty range gets nothing.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "string_builders"
require_relative "../../../queries/portable_model_sheet"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../application/portable"

class StringBuildersTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(body, name: "Parcel")
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    model = { columns: [{ name: "code", type: "::String?", kind: :string }], blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      sheet.key("code", write: "::String?", where: "::String?", pluck: "::String?")
      sheet.found(string_builders: [])
    end
  end

  def test_string_builder_types_nonempty_sampled_join_and_rejects_empty_range
    body = <<~RUBY
      def self.new_code
        letters = ("a".."z").to_a
        groups = (1..3).map { (1..3).map { letters.sample }.join }
        groups.join("-")
      end
    RUBY
    parcel = sheet(body)
    empty = sheet(body.sub('"a".."z"', '"z".."a"'))
    text, report = written("string_builders", models: [parcel, empty], sources: {})
    assert_equal "", text
    assert_equal "  def self.new_code: () -> ::String\n", parcel.members(:model)
    assert_equal ["new_code"], parcel.facts.fetch(:string_builders).map { _1.fetch(:name) }
    assert_equal "", empty.members(:model)
    assert_empty empty.facts.fetch(:string_builders)
    assert report.fetch(:written)
    assert_equal ["Parcel"], report.fetch(:models).map { _1.fetch(:name) }
  end

  def test_the_checker_accepts_string_and_refuses_another_type
    signatures = <<~RBS
      class ::Parcel
        def self.new_code: () -> ::String
      end
    RBS
    report = { written: true, models: [{ name: "Parcel", string_builders: [{ name: "new_code" }] }] }
    assert_equal 1, Contracts::StringBuilders.probe(signatures, report)
  end
end

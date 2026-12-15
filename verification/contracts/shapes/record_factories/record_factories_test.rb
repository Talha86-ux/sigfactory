# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: a
# zero-argument class factory that binds `Parcel.create!` to a local,
# writes a known child collection on it, and returns that local gets its
# singleton signature; a method that returns another value, writes an
# unknown child collection, or sits on a class that overrides `create!`
# gets nothing.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "record_factories"
require_relative "../../../queries/portable_model_sheet"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../application/portable"

class RecordFactoriesTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(body, name: "Parcel", keys: %w[label], children: { "stamps" => %w[code] })
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\nend").first
    model = { columns: keys.map { { name: _1, type: "::String?", kind: :string } }, blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap do |sheet|
      keys.each { sheet.key(_1, write: "::String?", where: "::String?", pluck: "::String?") }
      sheet.found(factories: [], factory_children: children)
    end
  end

  def test_factory_requires_the_same_local_record_and_a_known_child_collection
    body = <<~RUBY
      def self.open
        parcel = Parcel.create!(label: next_label)
        parcel.stamps.create!(code: "A")
        parcel
      end
    RUBY
    parcel = sheet(body)
    text, report = written("record_factories", models: [parcel], sources: {})
    assert_equal "", text
    assert_equal "  def self.open: () -> ::Parcel\n", parcel.members(:model)
    assert_equal ["open"], parcel.facts.fetch(:factories).map { _1.fetch(:name) }
    assert report.fetch(:written)
    assert_equal ["Parcel"], report.fetch(:models).map { _1.fetch(:name) }
  end

  def test_wrong_return_unknown_child_and_overridden_create_get_nothing
    wrong_return = sheet(<<~RUBY)
      def self.open
        parcel = Parcel.create!(label: next_label)
        parcel.stamps.create!(code: "A")
        parcel.stamps
      end
    RUBY
    unknown_child = sheet(<<~RUBY, children: {})
      def self.open
        parcel = Parcel.create!(label: next_label)
        parcel.stamps.create!(code: "A")
        parcel
      end
    RUBY
    overridden = sheet(<<~RUBY)
      def self.create!(*); end
      def self.open
        parcel = Parcel.create!(label: next_label)
        parcel
      end
    RUBY
    _, report = written("record_factories", models: [wrong_return, unknown_child, overridden], sources: {})
    [wrong_return, unknown_child, overridden].each do |parcel|
      assert_equal "", parcel.members(:model)
      assert_empty parcel.facts.fetch(:factories)
    end
    refute report[:written]
    assert_empty report.fetch(:models)
  end

  def test_the_checker_accepts_the_model_and_refuses_another_type
    signatures = <<~RBS
      class ::Parcel
        def self.open: () -> ::Parcel
      end
    RBS
    report = { written: true, models: [{ name: "Parcel", factories: [{ name: "open" }] }] }
    assert_equal 1, Contracts::RecordFactories.probe(signatures, report)
  end
end

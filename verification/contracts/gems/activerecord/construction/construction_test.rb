# frozen_string_literal: true

# Hold the constructor and the guard read by column writers together.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "construction"
require_relative "../../../../queries/portable_model_sheet"

class ConstructionTest < Minitest::Test
  include Contracts::ContractCase

  def sheet(body = "", complete: true)
    klass = Prism.parse("class Parcel\n#{body}\nend").value.statements.body.first
    PortableModelSheet.new("Parcel", {}, klass).tap { _1.found(writers_complete: complete) }
  end

  def test_the_parameters_arm_follows_the_sources
    [true, false].each do |parameters|
      model = sheet
      report = parameters ? { contracts: { strong_parameters: { sources: {} } } } : {}
      written("construction", models: [model], sources: {}, seen: Contracts::Construction::OBSERVATIONS, report:)
      assert model.facts.fetch(:class_construct)
      assert_equal parameters, model.facts.fetch(:construct_parameters)
      assert_equal parameters, model.members(:model).include?("::ActionController::Parameters")
      assert_includes model.members(:model), "(?::Parcel::create_attributes)"
    end
  end

  # The checker names a refused argument by how many overloads it has:
  # no overload of two takes it, or the one overload refuses it.
  def test_the_refusals_follow_the_overloads_the_model_has
    { true => "Ruby::UnresolvedOverloading", false => "Ruby::ArgumentTypeMismatch" }.each do |parameters, refused|
      probe = Contracts::Probe.new("Construction")
      Contracts::Construction.examples(probe, { "models" => [{ "name" => "Parcel", "parameters" => parameters, "id" => "::Integer?" }] })
      uses = probe.instance_variable_get(:@uses)
      assert_equal [nil, nil, refused, refused, Contracts::Probe::MISMATCH], uses.map(&:last)
    end
  end

  def test_a_custom_constructor_or_an_unknown_writer_stops_the_guard
    models = [sheet("def self.new = nil"), sheet("def initialize = nil"), sheet(complete: false)]
    written("construction", models:, sources: {}, seen: Contracts::Construction::OBSERVATIONS)
    models.each do |model|
      refute model.facts.fetch(:class_construct)
      assert_empty model.members(:model)
    end
  end

  def test_no_member_without_an_observation
    model = sheet
    written("construction", models: [model], sources: {})
    assert_empty model.members(:model)
  end

  def test_the_certificate_needs_the_written_constructor
    report = { models: [{ name: "Parcel", parameters: false }], observations: Contracts::Construction::OBSERVATIONS }
    signature = "class Parcel\n  def initialize: (?::Parcel::create_attributes) ?{ (::Parcel) -> void } -> void\nend\n"
    assert_equal [true, ""], certified("construction", report:, signatures: signature)
    [signature.lines.values_at(0, 2).join, signature.sub("create_attributes", "query_attributes")].each do |signatures|
      error = assert_raises(RuntimeError) { certified("construction", report:, signatures:) }
      assert_match(/Changed new contract/, error.message)
    end
  end
end

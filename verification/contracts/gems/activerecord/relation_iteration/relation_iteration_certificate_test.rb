# frozen_string_literal: true

# Holds the certificate of the iteration contract to what it is for: Lean
# accepts signatures whose each on a model's relation and collection
# yields the model's records and returns them, and refuses one that
# yields another type, returns another type, or leaves an overload out.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class RelationIterationCertificateTest < Minitest::Test
  include Contracts::ContractCase

  EACH = "  def each: () { (::Parcel) -> void } -> ::Array[::Parcel]\n" \
    "          | () -> ::Enumerator[::Parcel, ::Array[::Parcel]]\n"
  SIGNATURES = "class ::Parcel\nend\ninterface ::Parcel::_Query\n#{EACH}end\ninterface ::Parcel::_Rows\n#{EACH}end\n"

  def accepted(signatures, collection: true)
    certified("relation_iteration", report: { models: [{ name: "Parcel", collection: }] }, signatures:)
  end

  def test_the_overloads_of_iteration_are_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_another_element_or_result_is_refused
    ["{ (::Integer) -> void } -> ::Array[::Parcel]", "{ (::Parcel) -> void } -> ::Array[::Stamp]",
      "{ (::Parcel) -> void } -> ::Parcel"].each do |changed|
      passed, printed = accepted(SIGNATURES.sub("{ (::Parcel) -> void } -> ::Array[::Parcel]", changed))
      refute passed, changed
      assert_match(/iterates .*is false/m, printed)
    end
    refute accepted(SIGNATURES.sub("::Enumerator[::Parcel, ::Array[::Parcel]]", "::Enumerator[::Parcel, untyped]")).first
  end

  def test_an_overload_left_out_is_refused
    refute accepted(SIGNATURES.sub(/\n +\| \(\) -> ::Enumerator\[::Parcel, ::Array\[::Parcel\]\]/, "")).first
  end

  def test_the_collection_is_held_too
    refute accepted(SIGNATURES.sub("interface ::Parcel::_Rows\n#{EACH}end\n", "interface ::Parcel::_Rows\nend\n")).first
    assert_equal [true, ""], accepted(SIGNATURES.sub("interface ::Parcel::_Rows\n#{EACH}end\n", ""), collection: false)
  end

  MODELS = (1..MANY).map { "Parcel#{_1}" }.freeze

  def many(signatures) = certified("relation_iteration", report: { models: MODELS.map { { name: _1, collection: true } } }, signatures:)

  def iterations
    MODELS.map do |model|
      each = EACH.gsub("::Parcel", "::#{model}")
      "class ::#{model}\nend\ninterface ::#{model}::_Query\n#{each}end\ninterface ::#{model}::_Rows\n#{each}end\n"
    end.join
  end

  def test_many_models_are_accepted
    assert_equal [true, ""], many(iterations)
  end

  # An element that the application writes with a long type is refused by
  # Lean, not by the text that holds it.
  def test_a_wrong_element_among_many_models_is_refused
    refute many(iterations.sub("{ (::Parcel60) -> void } -> ::Array[::Parcel60]", "{ (::Parcel60) -> void } -> ::Array[#{LONG_TYPE}]")).first
    refute many(iterations.sub("::Enumerator[::Parcel60, ::Array[::Parcel60]]", "::Enumerator[#{LONG_TYPE}, ::Array[::Parcel60]]")).first
  end
end

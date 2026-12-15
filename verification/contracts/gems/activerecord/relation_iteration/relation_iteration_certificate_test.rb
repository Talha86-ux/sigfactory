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

  def test_the_overloads_of_iteration_are_accepted_and_each_change_is_refused
    assert_certificate(
      "another result of the enumerator" => [SIGNATURES.sub("::Enumerator[::Parcel, ::Array[::Parcel]]", "::Enumerator[::Parcel, untyped]")],
      "an overload left out" => [SIGNATURES.sub(/\n +\| \(\) -> ::Enumerator\[::Parcel, ::Array\[::Parcel\]\]/, "")],
      "the collection left out" => [SIGNATURES.sub("interface ::Parcel::_Rows\n#{EACH}end\n", "interface ::Parcel::_Rows\nend\n")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  # The old test held these changes to the statement of iteration, so
  # their refusal names that statement.
  def test_another_element_or_result_is_refused_by_the_statement_of_iteration
    written = "{ (::Parcel) -> void } -> ::Array[::Parcel]"
    assert_certificate(
      refused: /iterates .*is false/m,
      "another element" => [SIGNATURES.sub(written, "{ (::Integer) -> void } -> ::Array[::Parcel]")],
      "another element of the result" => [SIGNATURES.sub(written, "{ (::Parcel) -> void } -> ::Array[::Stamp]")],
      "another result" => [SIGNATURES.sub(written, "{ (::Parcel) -> void } -> ::Parcel")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  def test_the_collection_is_left_out_where_the_report_says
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

  # An element that the application writes with a long type is refused by
  # Lean, not by the text that holds it. Lean decides the statement of
  # iteration over many models in the kernel, and the kernel refuses the
  # proof of the false statement as an application type mismatch of
  # decide over iterates, not with "is false".
  def test_many_models_are_accepted_and_a_wrong_element_among_them_is_refused
    assert_certificate(
      refused: /\(kernel\) application type mismatch.*decide\s+\(iterates/m,
      "a long element of the result among many models" => [iterations.sub("{ (::Parcel60) -> void } -> ::Array[::Parcel60]", "{ (::Parcel60) -> void } -> ::Array[#{LONG_TYPE}]")],
      "a long element of the enumerator among many models" => [iterations.sub("::Enumerator[::Parcel60, ::Array[::Parcel60]]", "::Enumerator[#{LONG_TYPE}, ::Array[::Parcel60]]")]
    ) { |signatures = iterations| many(signatures) }
  end
end

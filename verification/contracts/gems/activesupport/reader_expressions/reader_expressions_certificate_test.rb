# frozen_string_literal: true

# Holds the certificate of the reader expression contract to what it is
# for: Lean accepts the result that each operation gives, and refuses a
# result written for another operation, whether the RBS alone changed or
# the operation the read found did. A floor of the guarded difference is
# stated for the run. Each case runs `certify` and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "reader_expressions"

class ReaderExpressionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  READERS = [
    { owner: "::Parcel", name: "labeled?", operation: "present?", result: "bool" },
    { owner: "::Parcel", name: "words", operation: "split", result: "::Array[::String]" },
    { owner: "::Parcel", name: "spare", operation: "guarded_difference", result: "::Integer?", floor: -2 }
  ].freeze

  def signatures(labeled: "bool", words: "::Array[::String]", spare: "::Integer?") = <<~RBS
    class ::Parcel
      def labeled?: () -> #{labeled}
      def words: () -> #{words}
      def spare: () -> #{spare}
    end
  RBS

  def accepted(readers: READERS, **types) = certified("reader_expressions", report: { readers: }, signatures: signatures(**types))

  def test_the_results_of_the_operations_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a result changed in the rbs alone" => { words: "bool" },
      "an operation that gives another result" => { readers: READERS.map { _1[:name] == "labeled?" ? _1.merge(operation: "split") : _1 } }
    ) { |**change| accepted(**change) }
  end

  def test_a_result_that_no_operation_gives_is_not_certified
    assert_raises(RuntimeError) { accepted(spare: "::Integer") }
  end

  def test_a_reader_that_the_rbs_lost_is_not_certified
    assert_raises(RuntimeError) do
      certified("reader_expressions", report: { readers: READERS }, signatures: "class ::Parcel\n  def words: () -> ::Array[::String]\nend\n")
    end
  end


  # As many readers as MANY on one model.
  NAMES = (1..MANY).map { "words_#{_1}" }.freeze

  def wide(last: "::Array[::String]")
    readers = NAMES.map { { owner: "::Parcel", name: _1, operation: "split", result: "::Array[::String]" } }
    signatures = "class ::Parcel\n#{NAMES.map { |name| "  def #{name}: () -> #{name == NAMES.last ? last : '::Array[::String]'}\n" }.join}end\n"
    certified("reader_expressions", report: { readers: }, signatures:)
  end

  def test_many_readers_are_accepted_and_a_result_changed_among_them_is_refused
    assert_certificate("a result changed among many readers" => { last: "bool" }) { |**change| wide(**change) }
  end
end

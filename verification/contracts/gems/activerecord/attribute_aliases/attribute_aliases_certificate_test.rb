# frozen_string_literal: true

# Holds the certificate of the attribute alias contract to what it is
# for: Lean accepts signatures that give each use of the alias the type
# of the same use of its column, and refuses a use that gives the alias
# another type or leaves it out. Each case runs `certify` and Lean on a
# made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class AttributeAliasesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::Parcel
      type create_attributes = { ?note: ::String? | ::Symbol, ?remark: ::String? | ::Symbol }
      type query_attributes = { ?note: ::String? | ::Array[::String?], ?remark: ::String? | ::Array[::String?] }
      def self.alias_attribute: (:remark, :note) -> void
      def note: () -> ::String?
      def remark: () -> ::String?
      def remark=: (::String?) -> void
    end
    interface ::Parcel::_Query
      def pluck: (:note) -> ::Array[::String?]
               | (:remark) -> ::Array[::String?]
               | (:note, :remark) -> ::Array[[(::String?), (::String?)]]
    end
  RBS

  def accepted(signatures) =
    certified("attribute_aliases", report: { models: [{ name: "Parcel", aliases: [{ name: "remark", column: "note" }] }] }, signatures:)

  def test_an_alias_typed_as_its_column_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a use that leaves the alias out: pluck" => [SIGNATURES.sub(/\n +\| \(:remark\) -> ::Array\[::String\?\]/, "")],
      "a use that leaves the alias out: create" => [SIGNATURES.sub(", ?remark: ::String? | ::Symbol }", " }")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  def test_the_pluck_of_the_alias_is_written
    refute_equal SIGNATURES, SIGNATURES.sub(/\n +\| \(:remark\) -> ::Array\[::String\?\]/, "")
  end

  # The old test held these changes to the statement of the alias, so
  # their refusal names that statement.
  def test_an_alias_with_another_type_in_one_use_is_refused_by_the_statement_of_the_alias
    assert_certificate(
      refused: /aliased .* = true\nis false/,
      "another type in one use: the reader" => [SIGNATURES.sub("def remark: () -> ::String?", "def remark: () -> ::String")],
      "another type in one use: create" => [SIGNATURES.sub("?remark: ::String? | ::Symbol }", "?remark: ::String? }")],
      "another type in one use: where" => [SIGNATURES.sub("?remark: ::String? | ::Array[::String?] }", "?remark: ::Integer? }")],
      "another type in one use: pluck" => [SIGNATURES.sub("(:remark) -> ::Array[::String?]", "(:remark) -> ::Array[::Integer?]")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end

  def test_a_declaration_that_names_another_column_is_refused
    error = assert_raises(RuntimeError) { accepted(SIGNATURES.sub("(:remark, :note) -> void", "(:remark, :label) -> void")) }
    assert_match(/alias_attribute is written as/, error.message)
  end

  # A model of many columns, whose aliased column has a long type: each
  # use the certificate reads is then a table of more than MANY keys.
  def wide_signatures(type = LONG_TYPE)
    columns = (1..MANY).map { ["field_#{_1}", "::Integer?"] } + [["note", type], ["remark", type]]
    <<~RBS
      class ::Parcel
        type create_attributes = { #{columns.map { "?#{_1}: #{_2} | ::Symbol" }.join(', ')} }
        type query_attributes = { #{columns.map { "?#{_1}: #{_2} | ::Array[#{_2}]" }.join(', ')} }
        def self.alias_attribute: (:remark, :note) -> void
      #{columns.map { "  def #{_1}: () -> #{_2}" }.join("\n")}
        def remark=: (#{type}) -> void
      end
      interface ::Parcel::_Query
        def pluck: #{columns.map { "(:#{_1}) -> ::Array[#{_2}]" }.join("\n             | ")}
      end
    RBS
  end

  # Lean decides the statement of the alias over many columns in the
  # kernel, and the kernel refuses the proof of the false statement as an
  # application type mismatch of decide over aliased, not with "is false".
  def test_an_alias_among_many_columns_is_accepted_and_another_type_is_refused
    signatures = wide_signatures
    changed = signatures.sub(/def remark: \(\) -> .*$/, "def remark: () -> ::String?")
    refute_equal signatures, changed
    assert_certificate(
      refused: /\(kernel\) application type mismatch.*decide\s+\(aliased/m,
      "another type of the reader among many columns" => [changed],
      "another type of pluck among many columns" => [signatures.sub(/\(:remark\) -> ::Array\[[^\n]*\]/) { _1.sub('"state_12"', '"state_13"') }]
    ) { |text = signatures| accepted(text) }
  end
end

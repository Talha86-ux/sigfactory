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

  def test_an_alias_typed_as_its_column_is_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_an_alias_with_another_type_in_one_use_is_refused
    [["def remark: () -> ::String?", "def remark: () -> ::String"],
      ["?remark: ::String? | ::Symbol }", "?remark: ::String? }"],
      ["?remark: ::String? | ::Array[::String?] }", "?remark: ::Integer? }"],
      ["(:remark) -> ::Array[::String?]", "(:remark) -> ::Array[::Integer?]"]].each do |written, changed|
      passed, printed = accepted(SIGNATURES.sub(written, changed))
      refute passed, changed
      assert_match(/aliased .* = true\nis false/, printed)
    end
  end

  def test_a_use_that_leaves_the_alias_out_is_refused
    refute_equal SIGNATURES, SIGNATURES.sub(/\n +\| \(:remark\) -> ::Array\[::String\?\]/, "")
    refute accepted(SIGNATURES.sub(/\n +\| \(:remark\) -> ::Array\[::String\?\]/, "")).first
    refute accepted(SIGNATURES.sub(", ?remark: ::String? | ::Symbol }", " }")).first
  end

  def test_a_declaration_that_names_another_column_is_refused
    error = assert_raises(RuntimeError) { accepted(SIGNATURES.sub("(:remark, :note) -> void", "(:remark, :label) -> void")) }
    assert_match(/alias_attribute is written as/, error.message)
  end
end

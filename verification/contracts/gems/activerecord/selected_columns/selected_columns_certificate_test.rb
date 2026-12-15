# frozen_string_literal: true

# Holds the certificate of the selected columns contract to what it is
# for: Lean accepts signatures whose select takes the model's columns
# and gives its relation, and takes a block and gives an Array of its
# records, and whose reselect takes the columns; it refuses another
# return, a missing column, and a missing arm. Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "selected_columns"

class SelectedColumnsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SELECT = Contracts::SelectedColumns.select("::Parcel", %w[id label])
  MEMBERS = Contracts::SelectedColumns.members("::Parcel", %w[id label])
  SIGNATURES = "class ::Parcel\n#{MEMBERS.gsub(/^  def /, '  def self.')}end\n" \
               "interface ::Parcel::_Query\n#{MEMBERS}end\ninterface ::Parcel::_Rows\n#{SELECT}end\n"

  def accepted(signatures, columns: %w[id label]) =
    certified("selected_columns", report: { models: [{ name: "Parcel", columns:, class: true, collection: true }] }, signatures:)

  def test_the_written_members_are_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_another_return_or_column_is_refused
    passed, printed = accepted(SIGNATURES.sub("-> ::Parcel::_Query", "-> untyped"))
    refute passed
    assert_match(/selects .*is false/m, printed)
    refute accepted(SIGNATURES, columns: %w[id label weight]).first
    refute accepted(SIGNATURES.sub("(:id | :label), *(:id | :label)) -> ::Parcel::_Query\n  ", "(:id | :label), *:id) -> ::Parcel::_Query\n  ")).first
  end

  def test_a_missing_arm_is_refused
    refute accepted(SIGNATURES.sub("    | () { (::Parcel) -> boolish } -> ::Array[::Parcel]\n", "")).first
    refute accepted(SIGNATURES.sub(/^interface ::Parcel::_Rows\n.*?end\n/m, "")).first
  end
end

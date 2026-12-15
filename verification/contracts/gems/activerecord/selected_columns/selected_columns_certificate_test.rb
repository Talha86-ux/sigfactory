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

  def test_the_written_members_are_accepted_and_each_change_is_refused
    assert_certificate(
      "another column: a column the rbs does not take" => { columns: %w[id label weight] },
      "another column: a rest argument of one column" => [SIGNATURES.sub("(:id | :label), *(:id | :label)) -> ::Parcel::_Query\n  ", "(:id | :label), *:id) -> ::Parcel::_Query\n  ")],
      "a missing arm: select with a block" => [SIGNATURES.sub("    | () { (::Parcel) -> boolish } -> ::Array[::Parcel]\n", "")],
      "a missing arm: select of the rows" => [SIGNATURES.sub(/^interface ::Parcel::_Rows\n.*?end\n/m, "")]
    ) { |signatures = SIGNATURES, columns: %w[id label]| accepted(signatures, columns:) }
  end

  # The old test held this change to the statement of select's return, so
  # its refusal names that statement.
  def test_another_return_is_refused_by_the_statement_of_select
    assert_certificate(
      refused: /selects .*is false/m,
      "another return" => [SIGNATURES.sub("-> ::Parcel::_Query", "-> untyped")]
    ) { |signatures = SIGNATURES| accepted(signatures) }
  end
end

# frozen_string_literal: true

# Check the field filters on a shop controller and the locked scalar table
# on source snippets. No application needs to boot.
require "minitest/autorun"
require_relative "strong_parameters"
require_relative "../../../contract_case"
require_relative "../../../../application/portable"

class StrongParametersTest < Minitest::Test
  include Contracts::ContractCase

  def test_a_field_list_is_accepted_without_changing_the_scalar_answer
    files = { "app/controllers/orders_controller.rb" => "class OrdersController < ActionController::Base\nend\n" }
    text, report = written("strong_parameters", files: files, sources: { STRONG => { table: Contracts::StrongParameters::SCALARS } })
    assert report[:written]
    assert_equal 3, Contracts::StrongParameters.probe(text, report)
  end

  STRONG = "lib/action_controller/metal/strong_parameters.rb"

  # What the contract adds to the evidence of one file, as its read of the
  # locked source does.
  def added(path, source)
    LockedFiles.file_evidence(path, source, ["BEGIN_MARKER"], "actionpack-example") do |file, text|
      next {} unless file.end_with?("/strong_parameters.rb")
      scalars = Contracts::StrongParameters.table(text)
      { table: scalars } if scalars == Contracts::StrongParameters::SCALARS
    end
  end

  def test_the_locked_scalar_table_requires_an_exact_match
    list = Contracts::StrongParameters::SCALARS.map { "  #{_1}," }.join("\n")
    source = "BEGIN_MARKER\nPERMITTED_SCALAR_TYPES = [\n#{list}\n]\n"
    proof = added(STRONG, source)
    assert_equal [1], proof[:lines]
    # The certificate hands Lean the table as this read gave it.
    assert_equal Contracts::StrongParameters::SCALARS, proof[:table]
    refute added("lib/other.rb", source).key?(:table)
    assert_nil added(STRONG, source.sub("  Numeric,", "  Object,"))
  end

  def test_a_table_that_is_not_one_constant_a_line_is_not_read
    assert_nil Contracts::StrongParameters.table("PERMITTED_SCALAR_TYPES = [String, Symbol]\n")
  end
end

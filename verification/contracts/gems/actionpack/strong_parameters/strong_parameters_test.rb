# frozen_string_literal: true

require "minitest/autorun"
require_relative "strong_parameters"

class StrongParametersTest < Minitest::Test
  STRONG = "lib/action_controller/metal/strong_parameters.rb"

  # What the contract adds to the evidence of one file, as its read of the
  # locked source does.
  def added(path, source)
    PortableParameters.source_evidence(path, source, ["BEGIN_MARKER"], "actionpack-example") do |file, text|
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

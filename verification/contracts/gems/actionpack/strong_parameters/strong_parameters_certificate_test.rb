# frozen_string_literal: true

# Holds the certificate of the parameter contract to what it is for: Lean
# accepts the alias that the table gives, and refuses one that lost a class,
# also when the generator's own list lost the same class, and one that
# holds another class. Each case runs the writer and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../certificate_case"
require_relative "strong_parameters"

class StrongParametersCertificateTest < Minitest::Test
  include Contracts::CertificateCase

  STRONG = "lib/action_controller/metal/strong_parameters.rb"
  TABLE = Contracts::StrongParameters::SCALARS
  ALIAS = (TABLE - %w[NilClass TrueClass FalseClass]).map { "::#{_1}" } + ["bool"]

  # Whether Lean accepts the certificate for a report and an RBS file with
  # these lists, with what Lean printed.
  def accepted(table: TABLE, scalars: TABLE, names: ALIAS)
    certified("strong_parameters", report: { sources: { STRONG => { table: table } }, scalars: scalars }, signatures: <<~RBS)
      module ::ActionController
        type scalar_parameter = #{names.join(" | ")}
        type parameter_value = scalar_parameter | ::ActionController::Parameters | ::Array[::Object] | nil
      end
      class ::ActionController::Parameters
        def []: (::String | ::Symbol) -> ::ActionController::parameter_value
        def expect: (::Symbol) -> ::ActionController::scalar_parameter
      end
    RBS
  end

  def test_the_alias_that_the_table_gives_is_accepted
    assert_equal [true, ""], accepted
  end

  # The generator writes the report's list and the alias from one constant,
  # so a class it drops is gone from both. The table is the source's.
  def test_a_class_taken_out_of_the_report_and_the_alias_is_refused
    taken, printed = accepted(scalars: TABLE - %w[Numeric], names: ALIAS - %w[::Numeric])
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_class_changed_in_the_alias_alone_is_refused
    refute accepted(names: ALIAS.map { _1 == "::Numeric" ? "::Integer" : _1 }).first
  end

  def test_an_alias_wider_than_the_table_is_refused
    refute accepted(names: ALIAS + ["::Object"]).first
  end

  # A lock whose own table dropped a class gives a narrower alias, and that
  # alias is the right one for it.
  def test_a_table_that_dropped_a_class_takes_the_alias_without_it
    assert accepted(table: TABLE - %w[Numeric], scalars: TABLE - %w[Numeric], names: ALIAS - %w[::Numeric]).first
  end
end

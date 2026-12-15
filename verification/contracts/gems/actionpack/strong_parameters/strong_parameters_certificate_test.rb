# frozen_string_literal: true

# Holds the certificate of the parameter contract to what it is for: Lean
# accepts the alias that the table gives, and refuses one that lost a class,
# also when the generator's own list lost the same class, and one that
# holds another class. Each case runs the writer and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "strong_parameters"

class StrongParametersCertificateTest < Minitest::Test
  include Contracts::ContractCase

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
                    | (::Hash[::Symbol, ::Array[::Symbol]]) -> untyped
      end
    RBS
  end

  # The generator writes the report's list and the alias from one constant,
  # so a class it drops is gone from both. The table is the source's.
  def test_the_alias_that_the_table_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a class taken out of the report and the alias" => { scalars: TABLE - %w[Numeric], names: ALIAS - %w[::Numeric] },
      "a class changed in the alias alone" => { names: ALIAS.map { _1 == "::Numeric" ? "::Integer" : _1 } },
      "an alias wider than the table" => { names: ALIAS + ["::Object"] }
    ) { |**change| accepted(**change) }
  end

  # A lock whose own table dropped a class gives a narrower alias, and that
  # alias is the right one for it.
  def test_a_table_that_dropped_a_class_takes_the_alias_without_it
    assert accepted(table: TABLE - %w[Numeric], scalars: TABLE - %w[Numeric], names: ALIAS - %w[::Numeric]).first
  end
end

# frozen_string_literal: true

# Holds the certificate of the record factory contract to what it is for:
# Lean accepts signatures that declare each factory as a zero-argument
# singleton method returning the model, and refuses a wrong return type,
# a factory with parameters, and a factory left out. Each case runs
# `certify` and Lean on a made-up output folder, so it needs `lean` and
# no application.

require "minitest/autorun"
require_relative "../../contract_case"

class RecordFactoriesCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    class ::Parcel
      def self.open: () -> ::Parcel
    end
  RBS

  def accepted(signatures, names = %w[open]) =
    certified("record_factories", report: { models: [{ name: "Parcel", factories: names.map { { name: _1 } } }] }, signatures:)

  def test_declared_factories_are_accepted
    assert_equal [true, ""], accepted(SIGNATURES)
  end

  def test_a_factory_with_another_return_type_or_parameters_is_refused
    ["() -> ::Integer", "(::String) -> ::Parcel"].each do |changed|
      passed, printed = accepted(SIGNATURES.sub("() -> ::Parcel", changed))
      refute passed, changed
      assert_match(/declared .*is false/m, printed)
    end
  end

  def test_a_factory_left_out_is_refused
    refute accepted("class ::Parcel\nend\n").first
    refute accepted(SIGNATURES, %w[open seal]).first
  end

  NAMES = (1..MANY).map { "open_#{_1}" }.freeze
  def factories(names = NAMES) = "class ::Parcel\n#{names.map { "  def self.#{_1}: () -> ::Parcel\n" }.join}end\n"

  def test_many_factories_are_accepted
    assert_equal [true, ""], accepted(factories, NAMES)
  end

  # A factory that the application writes with a long type is refused by
  # Lean, not by the text that holds it.
  def test_a_wrong_factory_among_many_is_refused
    refute accepted(factories.sub("open_60: () -> ::Parcel", "open_60: () -> #{LONG_TYPE}"), NAMES).first
    refute accepted(factories(NAMES.drop(1)), NAMES).first
  end
end

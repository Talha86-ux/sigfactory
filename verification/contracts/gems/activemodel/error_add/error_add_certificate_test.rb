# frozen_string_literal: true

# Lean holds the class of what each call of ActiveModel::Errors#add gave
# to the class Error.new makes, and to the class the type the gem ships
# returns. Each change below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "error_add"

class ErrorAddCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::ErrorAdd

  def report(**changed)
    { "observations" => CONTRACT::SEEN.merge(changed.transform_keys(&:to_s)) }
  end

  def certify(**changed) = certified("error_add", report: report(**changed), signatures: "")

  def test_lean_holds_the_results_to_the_model_and_each_change_is_refused
    assert_certificate(
      "an add that gave the errors object" => { plain: ["ActiveModel::Errors", true] },
      "an add that gave an error it did not append last" => { typed: ["ActiveModel::Error", false] },
      "a strict add that returned" => { strict: "returned" }
    ) { |**changed| certify(**changed) }
  end

  def test_a_shipped_type_of_another_class_is_refused
    shipped = CONTRACT.gives.map { _1.merge(type: _1.fetch(:type).sub("-> ::ActiveModel::Error", "-> ::ActiveModel::Errors")) }
    original = CONTRACT.method(:gives)
    CONTRACT.define_singleton_method(:gives) { |*args, **options| args.empty? && options.empty? ? shipped : original.(*args, **options) }
    taken, printed = begin
      certify
    ensure
      CONTRACT.singleton_class.send(:remove_method, :gives)
    end
    refute taken
    assert_match Contracts::ContractCase::REFUSED, printed
  end
end

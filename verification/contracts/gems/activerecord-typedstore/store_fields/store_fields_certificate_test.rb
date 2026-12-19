# frozen_string_literal: true

# Lean holds what the conformance saw of a typed store's block and its
# declarations to the model, and the types the gem ships to what the
# model gives. Each change below takes one answer away, and Lean refuses
# it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "store_fields"

class StoreFieldsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::StoreFields
  SEEN = { "model_self" => true, "builder" => true, "fields" => %w[string boolean integer] }.freeze

  def certify(**changed) = certified("store_fields", report: { "observations" => SEEN.merge(changed.transform_keys(&:to_s)) }, signatures: "")

  def test_lean_holds_the_store_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a block whose self was the builder" => { model_self: false },
      "a block that got something else" => { builder: false },
      "a declaration that gave a field of another type" => { fields: %w[string string integer] }
    ) { |**changed| certify(**changed) }
  end

  def test_a_shipped_type_of_another_class_is_refused
    shipped = CONTRACT.gives.map { _1.merge(type: _1.fetch(:type).sub("-> ::ActiveRecord::TypedStore::Field", "-> untyped")) }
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

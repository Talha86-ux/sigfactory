# frozen_string_literal: true

# Lean holds the types the gem ships for first, last, and take on each
# receiver to the shapes the model gives. Each change below widens or
# narrows one shipped type, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "record_finders"

class RecordFindersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::RecordFinders

  def certify = certified("record_finders", report: {}, signatures: "")

  def with_shipped(method, from, to)
    shipped = CONTRACT.gives.map { _1.fetch(:method) == method ? _1.merge(type: _1.fetch(:type).sub(from, to)) : _1 }
    original = CONTRACT.method(:gives)
    CONTRACT.define_singleton_method(:gives) { |*args, **options| args.empty? && options.empty? ? shipped : original.(*args, **options) }
    yield
  ensure
    CONTRACT.singleton_class.send(:remove_method, :gives)
  end

  def test_lean_holds_the_shipped_types_to_the_model
    assert_equal [true, ""], certify
  end

  def test_each_changed_type_is_refused
    [["%{model}::ActiveRecord_Relation#first", "-> ::%{model}?", "-> ::%{model}"],
     ["%{model}::ActiveRecord_Associations_CollectionProxy#last", "-> ::Array[::%{model}]", "-> ::Array[::%{model}]?"],
     ["%{model}::<<self#take!", "-> ::%{model}", "-> ::%{model}?"]].each do |method, from, to|
      taken, printed = with_shipped(method, from, to) { certify }
      refute taken, method
      assert_match Contracts::ContractCase::REFUSED, printed
    end
  end
end

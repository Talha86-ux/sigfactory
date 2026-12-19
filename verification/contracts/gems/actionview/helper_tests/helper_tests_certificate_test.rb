# frozen_string_literal: true

# Lean holds the helper module each test of the conformance included to
# the module the model's lookup gives for the test's name. Each change
# below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "helper_tests"

class HelperTestsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::HelperTests

  def report(changed)
    { "observations" => { "included" => CONTRACT::INCLUDED.merge(changed) } }
  end

  def certify(changed = {}) = certified("helper_tests", report: report(changed), signatures: "")

  def test_lean_holds_the_included_modules_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a nested name that kept its own missing module" => { "Admin::OrdersHelperTest" => "Admin::OrdersHelper" },
      "a test whose name leads to a class that included it" => { "CartTest" => "Cart" },
      "a tests call that did not win" => { "PricesTest" => nil },
      "a test that included nothing for its own module" => { "ShelfHelperTest" => nil }
    ) { |**changed| certify(changed.transform_keys(&:to_s)) }
  end

  def test_a_test_the_conformance_did_not_make_stops_the_certificate
    assert_raises(KeyError) do
      certified("helper_tests", report: { "observations" => { "included" => CONTRACT::INCLUDED.except("CartTest") } }, signatures: "")
    end
  end
end

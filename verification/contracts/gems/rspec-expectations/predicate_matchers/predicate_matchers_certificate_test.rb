# frozen_string_literal: true

# Lean holds what each form the conformance called made, to its model of
# method_missing. Each change below makes a form give another answer, or
# takes one away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "predicate_matchers"

class PredicateMatchersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::PredicateMatchers::SEEN
  MATCHERS = SEEN.fetch("matchers")

  def certify(**changes)
    certified("predicate_matchers", report: { "observations" => SEEN.merge(changes.transform_keys(&:to_s)) }, signatures: "")
  end

  def test_lean_holds_each_form_and_each_change_is_refused
    assert_certificate(
      "a have_ name that made a BePredicate" => { matchers: MATCHERS.merge("have_x" => "RSpec::Matchers::BuiltIn::BePredicate") },
      "another name that made a matcher" => { matchers: MATCHERS.merge("other" => "RSpec::Matchers::BuiltIn::Has") },
      "a class the model does not hold" => { matchers: MATCHERS.merge("other" => "Object") },
      "a matcher that did not match" => { predicates: SEEN.fetch("predicates").merge("be_a_x" => false) },
      "an object that responds to another name" => { responds: SEEN.fetch("responds").merge("other" => true) },
      "no be_an_ form seen" => { matchers: MATCHERS.except("be_an_x") }
    ) { |**changed| certify(**changed) }
  end
end

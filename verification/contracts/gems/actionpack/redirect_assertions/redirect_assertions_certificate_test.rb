# frozen_string_literal: true

# Holds the certificate of the redirect assertion contract to what it is
# for: Lean accepts responses whose assertion with no status passed on a
# redirection alone, and refuses one that says the default check passed on
# a success; Ruby refuses a written method with another overload. Each case
# runs `certify` and Lean on a made-up output folder, so it needs `lean`
# and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "redirect_assertions"

class RedirectAssertionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ROWS = [[302, true], [303, true], [307, true], [304, true], [200, false]].map { { status: _1, default: _2 } }.freeze
  OVERLOADS = Contracts::RedirectAssertions::OVERLOADS

  def signatures(overloads)
    <<~RBS
      class ::ActionDispatch::IntegrationTest
        type redirect_match = ::String | ::Regexp
        type redirect_status = ::Integer | ::Symbol
        def assert_redirected_to: #{overloads.join("\n                          | ")}
      end
    RBS
  end

  def accepted(rows: ROWS, overloads: OVERLOADS)
    certified("redirect_assertions", report: { observations: { assertions: rows } }, signatures: signatures(overloads))
  end

  def test_the_observed_responses_are_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_default_check_that_passed_on_a_success_is_refused
    taken, printed = accepted(rows: ROWS + [{ status: 200, default: true }])
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_default_check_that_failed_on_a_redirection_is_refused
    refute accepted(rows: [{ status: 302, default: false }]).first
  end

  def test_another_overload_is_refused
    error = assert_raises(RuntimeError) { accepted(overloads: OVERLOADS.first(2)) }
    assert_equal "Changed redirect assertion", error.message
  end
end

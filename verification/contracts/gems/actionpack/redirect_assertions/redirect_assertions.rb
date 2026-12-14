# frozen_string_literal: true

# The contract of `assert_redirected_to` in an integration test: it takes
# a string or a pattern, and a status as a keyword or in a hash, and
# returns true. README.md beside this file says what it stands on.
#
# Boundary: this file reads the locked source, the report of the
# integration stage, and what the conformance saw, and writes signatures.
# It loads no gem of the application; redirect_assertions_conformance.rb
# does.

require_relative "../../../contract"

module Contracts
  class RedirectAssertions < Contract
    about "assert_redirected_to in an integration test: a string or a pattern and a status, returning true."
    after "redirects"

    stands_on "actionpack", "lib/action_dispatch/testing/assertions/response.rb" => [
      "def assert_redirected_to(url_options = {}, options = {}, message = nil)", "assert_response(status, message)",
      "return true if url_options === @response.location", "assert_operator redirect_expected, :===, redirect_is, message"
    ]
    stands_on "rack", "lib/rack/response.rb" => ["def redirection?;         status >= 300 && status < 400;        end"]
    stands_on "minitest", "lib/minitest/assertions.rb" => ["def assert test, msg = nil", "true",
      "def assert_operator o1, op, o2 = UNDEFINED, msg = nil", "assert o1.__send__(op, o2), msg"]
    at_run_time "ActionDispatch::Assertions::ResponseAssertions::RESPONSE_PREDICATES",
      guarded: "the status with none given is :redirect, which the table maps to redirection?; the conformance sees that check pass on 300 to 399 alone"
    at_run_time "Rack::Utils::SYMBOL_TO_STATUS_CODE",
      free: "the contract takes any Symbol as a status and types no entry of the table; an unknown symbol raises, which a type does not say"
    # It runs the assertion in an integration test on responses of its own.
    observed_by "redirect_assertions_conformance"
    assumes "standard response assertions after a request"

    # The overloads as RBS prints them. The contract writes them from this
    # literal, and the certificate holds the written method to it.
    OVERLOADS = ["(redirect_match, ?::String?) -> true", "(redirect_match, status: redirect_status) -> true",
      "(redirect_match, { status: redirect_status }, ?::String?) -> true"].freeze

    def self.write(page)
      page.stop("no matching integration sources") unless page.report[:integration][:sources]
      seen = page.observed
      page.add(<<~RBS)
        class ::ActionDispatch::IntegrationTest
          type redirect_match = ::String | ::Regexp
          type redirect_status = ::Integer | ::Symbol
          def assert_redirected_to: #{OVERLOADS.join("\n                          | ")}
        end
      RBS
      page.note(observations: seen)
    end

    def self.examples(probe, _report)
      probe.inherits "::ActionDispatch::IntegrationTest"
      probe.accepts 'assert_redirected_to("/records")', as: "true"
      probe.accepts "assert_redirected_to(/records/, status: 307)", as: "true"
      probe.accepts 'assert_redirected_to("/records", { status: :ok }, "message")', as: "true"
      probe.refuses 'assert_redirected_to("/records")', as: "::Integer"
      probe.refuses "assert_redirected_to(1)", as: "true", because: "Ruby::ArgumentTypeMismatch"
    end

    def self.certify(lean, report, signatures)
      written = signatures.methods("ActionDispatch::IntegrationTest", :assert_redirected_to).select { _1.kind == :instance }
      raise "Missing or ambiguous redirect assertion" unless written.one?
      raise "Changed redirect assertion" unless written.first.overloads.map { _1.method_type.to_s }.sort == OVERLOADS.sort
      report.fetch("observations").fetch("assertions").each do |row|
        lean.decide "checkAssertion", Integer(row.fetch("status")), row.fetch("default"),
          about: "One response the conformance asserted on: the default check passes only on a redirection."
      end
    end
  end
end

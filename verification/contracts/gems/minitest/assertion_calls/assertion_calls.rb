# frozen_string_literal: true

# The contract of the match and collection assertions of a test: what
# `assert_match`, `assert_empty`, `assert_includes`, and the Rails alias
# `assert_no_match` give back when they pass. README.md beside this file
# says what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# assertion_calls_conformance.rb does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class AssertionCalls < Contract
    about "The match and collection assertions of a test: assert_match, assert_empty, assert_includes, and assert_no_match."
    # After the signatures of the test helpers, which leave these four
    # out (contracts/gems/activesupport/assertions) so that this contract
    # writes them.
    after "assertions"

    at_run_time "Regexp.last_match", assumed: "After a successful match the last match in this method is the MatchData for that comparison."
    at_run_time "empty? and include? on the tested value", free: "The answers decide whether the assertion passes. A failed assertion raises."

    stands_on "minitest", "lib/minitest/assertions.rb" => ["def assert_match matcher, obj, msg = nil",
      "matcher = Regexp.new Regexp.escape matcher if String === matcher",
      "assert matcher =~ obj, msg", "Regexp.last_match",
      "assert_predicate obj, :empty?, msg", "assert_operator collection, :include?, obj, msg",
      "refute_operator matcher, :=~, obj, msg"]
    stands_on "activesupport", "lib/active_support/test_case.rb" => ["alias :assert_no_match :refute_match"]
    # It calls each assertion in a child Ruby on the locked Minitest, with
    # the test case of the locked Active Support.
    observed_by "assertion_calls_conformance", on: :archives

    # What each assertion gives back when it passes, in the outcomes of the
    # Lean model. Each one raises when it fails.
    RESULTS = { "assert_match" => "matchData", "assert_empty" => "passed",
      "assert_includes" => "passed", "assert_no_match" => "passed" }.freeze
    # The outcome that each written return type stands for.
    OUTCOMES = { "::MatchData" => "matchData", "true" => "passed" }.freeze
    # The class that each assertion is written on.
    OWNERS = { "assert_no_match" => "ActiveSupport::TestCase" }.freeze

    def self.write(page)
      seen = page.observed(passed: RESULTS, failed: RESULTS.keys.to_h { [_1, "raised"] })
      page.add(<<~RBS)
        module ::Minitest::Assertions
          interface _AssertionIncludes[A]
            def include?: (A) -> boolish
          end

          def assert_match: ((::Regexp | ::String), ::String?, ?::String?) -> ::MatchData
          def assert_empty: (top, ?::String?) -> true
          def assert_includes: [A] (_AssertionIncludes[A], A, ?::String?) -> true
        end
        class ::ActiveSupport::TestCase
          def assert_no_match: ((::Regexp | ::String), ::String?, ?::String?) -> true
        end
      RBS
      page.note(passed: seen.fetch("passed"), failed: seen.fetch("failed"))
    end

    def self.examples(probe, _report)
      probe.inherits "::ActiveSupport::TestCase"
      probe.accepts 'assert_match(/x/, "x")', as: "::MatchData"
      probe.accepts 'assert_no_match(".", "x")', as: "true"
      probe.accepts "assert_empty([])", as: "true"
      probe.accepts 'assert_includes(["x"], "x")', as: "true"
      probe.refuses 'assert_match(/x/, "x")', as: "true"
      probe.refuses 'assert_match(123, "x")', because: "Ruby::ArgumentTypeMismatch"
    end

    def self.certify(lean, report, signatures)
      RESULTS.each_key do |name|
        returns = signatures.returns(OWNERS.fetch(name, "Minitest::Assertions"), name) or raise "#{name} is not written once with one overload"
        written = OUTCOMES.fetch(returns)
        lean.decide "checkAssertion", lean.tuple(lean.tag(report.fetch("passed").fetch(name)),
          lean.tag(report.fetch("failed").fetch(name)), lean.tag(written)),
          about: "What #{name} gave when it passed and when it failed, and what it gives back as written."
      end
    end
  end
end

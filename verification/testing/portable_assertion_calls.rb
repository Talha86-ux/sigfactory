# frozen_string_literal: true

# Extend the assertion declarations only when the locked methods conformance.
require_relative "../web/portable_parameters"

module PortableAssertionCalls
  # The conformance calls each assertion in a child on the archived Minitest.
  OBSERVED_BY = %w[assertion_calls_conformance].freeze

  MINITEST = "lib/minitest/assertions.rb"
  RAILS = "lib/active_support/test_case.rb"
  SOURCES = {
    "minitest" => { MINITEST => ["def assert_match matcher, obj, msg = nil",
      "matcher = Regexp.new Regexp.escape matcher if String === matcher",
      "assert matcher =~ obj, msg", "Regexp.last_match",
      "assert_predicate obj, :empty?, msg", "assert_operator collection, :include?, obj, msg",
      "refute_operator matcher, :=~, obj, msg"] },
    "activesupport" => { RAILS => ["alias :assert_no_match :refute_match"] }
  }.freeze
  RESULTS = { "assert_match" => "matchData", "assert_empty" => "passed",
    "assert_includes" => "passed", "assert_no_match" => "passed" }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SOURCES)
    return { unresolved: "missing locked assertion sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  def self.render(signature, path, lock, cache)
    return [signature, { unresolved: "no assertion conformance" }] unless File.file?(path)
    conformance = JSON.parse(File.binread(path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different assertion sources" unless conformance.slice("lock", "sources") == expected
    raise "Different assertion conformance outcomes" unless conformance.fetch("passed") == RESULTS &&
      conformance.fetch("failed") == RESULTS.keys.to_h { [_1, "raised"] }
    extension = <<~RBS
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
    probes = probe(signature + extension)
    [signature + extension, { observations: conformance, probes:, certificate: certificate(extension, conformance) }]
  end

  def self.probe(signature)
    ruby = <<~RUBY
      class AssertionCallsProbe < ActiveSupport::TestCase
        def matched = assert_match(/x/, "x")
        def absent = assert_no_match(".", "x")
        def empty(values) = assert_empty(values)
        def includes_word = assert_includes(["x"], "x")
        def wrong_return = assert_match(/x/, "x")
        def wrong_pattern = assert_match(123, "x")
      end
    RUBY
    rbs = <<~RBS
      class AssertionCallsProbe < ::ActiveSupport::TestCase
        def matched: () -> ::MatchData
        def absent: () -> true
        def empty: (::Array[::String]) -> true
        def includes_word: () -> true
        def wrong_return: () -> true
        def wrong_pattern: () -> void
      end
    RBS
    diagnostics = Portable.measure({ "test/assertion_calls_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[6, "Ruby::MethodBodyTypeMismatch"], [7, "Ruby::ArgumentTypeMismatch"]]
    raise "Unexpected collection assertion diagnostics #{diagnostics}" unless
      diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 4, rejected: expected.size }
  end

  def self.certificate(extension, conformance)
    signatures = RBS::Parser.parse_signature(extension).last.flat_map do |declaration|
      declaration.members.grep(RBS::AST::Members::MethodDefinition)
    end.to_h do |member|
      [member.name.to_s, { "::MatchData" => "matchData", "true" => "passed" }.fetch(member.overloads.first.method_type.type.return_type.to_s)]
    end
    rows = RESULTS.keys.map do |name|
      "(.#{conformance.fetch('passed').fetch(name)}, .#{conformance.fetch('failed').fetch(name)}, .#{signatures.fetch(name)})"
    end.join(", ")
    <<~LEAN
      import AssertionPath
      open Sigfactory.AssertionPath
      example : [#{rows}].all checkAssertion = true := by decide
    LEAN
  end
end

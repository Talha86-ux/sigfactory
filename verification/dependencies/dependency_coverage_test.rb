# frozen_string_literal: true

require "minitest/autorun"
require_relative "dependency_coverage"

class DependencyCoverageTest < Minitest::Test
  def method_row(name, evidence = {})
    { "path" => "lib/sample.rb", "owner" => "Sample", "name" => name, "singleton" => true, "evidence" => evidence }
  end

  def test_parameter_slots_keep_distinct_kinds_of_missing_type_information
    signature = RBS::Parser.parse_method_type("(::String, ::Array[top], top, ::Array[untyped]) -> ::Integer")
    counts = DependencyCoverage.type_counts(DependencyCoverage.parameter_types(signature.type))
    assert_equal({ "constrained" => 1, "shape_only" => 1, "top" => 1, "untyped" => 1 }, counts)
  end

  def test_conformance_accounts_for_all_source_candidates
    source = [method_row("found"), method_row("rejected"), method_row("needs_runtime"), method_row("unknown", nil)]
    package = { "name" => "sample", "id" => "sample-1.0", "sha256" => "digest", "methods" => source, "direct" => false }
    selected = package.merge("methods" => source.map { _1["name"] == "needs_runtime" ? _1.except("evidence") : _1 })
    accepted = [{ "key" => ["sample", "lib/sample.rb", "Sample", true, "found"] }]
    rejected = [{ "key" => ["sample", "lib/sample.rb", "Sample", true, "rejected"], "reason" => "no conformance" }]
    signatures = DependencyCoverage.rbs_members("module ::Sample\n  def self.found: (top) -> ::Integer\nend\n")
    result = DependencyCoverage.package(package, selected, "sample-1.0", accepted, rejected, signatures)
    assert_equal({ "emitted" => 1, "rejected" => 1, "conformance_unsupported" => 1, "uninferred" => 1, "outside_conformance" => 0 },
      result.fetch(:outcomes))
    skipped = DependencyCoverage.package(package, nil, "sample-1.0", [], [], {})
    assert_equal 4, skipped.fetch(:outcomes).fetch("outside_conformance")
    assert skipped.fetch(:activated)
    refute skipped.fetch(:selected)
    assert_raises(RuntimeError) { DependencyCoverage.package(package, selected, "sample-1.0", accepted, [], signatures) }
  end

  def test_storage_counts_constructors_and_readers_without_counting_the_class_twice
    candidate = { "owner" => "Sample", "path" => "lib/sample.rb", "constructor" => 7, "sha256" => "digest" }
    selected = { "gems" => [{ "name" => "sample", "stored" => [candidate] }] }
    outcome = candidate.merge("gem" => "sample", "readers" => [{}, {}], "identity_checks" => 10)
    report = { packages: [{ name: "sample", outcomes: { "emitted" => 1 } }], summary: { outcomes: { "emitted" => 1 } } }

    DependencyCoverage.add_storage(report, selected, { verified: [outcome], rejected: [] })
    summary = report.fetch(:summary)
    assert_equal 5, summary.fetch(:total_rbs_members)
    assert_equal 1, summary.fetch(:packages_with_generated_rbs)
    assert_equal 10, summary.fetch(:stored).fetch(:identity_checks)
    assert_raises(RuntimeError) { DependencyCoverage.add_storage(report, selected, { verified: [outcome, outcome], rejected: [] }) }
  end
end

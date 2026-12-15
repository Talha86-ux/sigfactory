# frozen_string_literal: true

# Check the certificates outside contract folders with long shop inputs.
# Each pair changes one claim. Only a refusal by Lean counts as a failure
# of that claim, so a broken import or a parse error cannot pass the test.

require "hegel"
require "minitest/autorun"
require "open3"
require "tmpdir"
require_relative "../dependencies/dependency_coverage"
require_relative "../dependencies/dependency_preflight"
require_relative "../dependencies/portable_gem_constants"
require_relative "../models/migration_compatibility"
require_relative "../returns/dependency_record_certificates"
require_relative "../returns/indexed_certificates"
require_relative "../web/rails_status_contract"

class CertificateWritersTest < Minitest::Test
  include Hegel::Syntax::Methods

  BUILD = Dir.mktmpdir
  Minitest.after_run { FileUtils.remove_entry(BUILD) }
  LONG = "parcel" * 17

  def compile(name)
    output = File.join(BUILD, "#{name}.olean")
    return if File.exist?(output)

    source = File.join(__dir__, "#{name}.lean")
    File.read(source).scan(/^import (\w+)/) { |dep| compile(dep.first) }
    log, status = Open3.capture2e({ "LEAN_PATH" => BUILD }, "lean", "-o", output, source)
    assert status.success?, log
  end

  def check_pair(good, bad)
    compile(good.match(/^import (\w+)/)[1])
    [good, bad].each_with_index do |source, index|
      assert_includes source, Contracts::Lean::DECIDED
      path = File.join(BUILD, "Shop.lean")
      File.write(path, source)
      log, status = Open3.capture2e({ "LEAN_PATH" => BUILD }, "lean", path)
      assert_equal index.zero?, status.success?, log
      assert_match(/is false/, log) unless index.zero?
    end
  end

  def test_package_counts
    counts = DependencyCoverage::CANDIDATE_COUNTS.to_h { [_1, 0] }
    row = { public_source_candidates: 1, outcomes: counts.merge("emitted" => 1) }
    total = { public_source_candidates: 60, outcomes: counts.merge("emitted" => 60) }
    packages = Array.new(60, row)
    check_pair DependencyCoverage.certificate(packages:, summary: total),
               DependencyCoverage.certificate(packages:, summary: row)
  end

  def test_a_blocker_anywhere_in_a_long_list_refuses_readiness
    Hegel.test(test_cases: 8, database: nil) do |tc|
      size = tc.draw(integers(min_value: 60, max_value: 120))
      missing = tc.draw(integers(min_value: 0, max_value: size - 1))
      requirements = Array.new(size, { status: "available" })
      requirements[missing] = { status: "missing" }
      row = { requirements:, no_known_blocker: false }
      check_pair DependencyPreflight.certificate(entries: [row]),
                 DependencyPreflight.certificate(entries: [row.merge(no_known_blocker: true)])
    end
  end

  def test_constant_counts
    entries = 60.times.to_h { |i| ["Parcel#{i}", { "instance" => [], "singleton" => [] }] }
    proof = PortableGemConstants.certificate(entries)
    # Every natural count is valid. A claim that the list fails is false.
    check_pair proof, proof.sub("= true", "= false")
  end

  def test_removed_model
    model = { owner: LONG, table: "parcels", columns: [], associations: [] }
    schema = { models: [model], tables: {} }
    op = { kind: :read_column, model: LONG, column: "stamp", expects_non_nil: false }
    removed = { kind: :model_removed, model: LONG }
    current = schema.merge(models: [])
    check_pair MigrationCompatibility.certificate(schema, current, [{ op:, expected: removed }]),
               MigrationCompatibility.certificate(schema, current, [{ op:, expected: nil }])
  end

  def render(writer, evidence, observed, signature)
    key = ["Parcel", false, "label"]
    writer.render([{ "key" => key, "evidence" => evidence }],
                  [{ "key" => key, "cases" => 1 }.merge(observed)],
                  "class Parcel\n  def label: #{signature}\nend\n")
  end

  def test_branches
    tree = { "result" => "::String" }
    6.times { |i| tree = { "argument" => i, "yes" => tree, "no" => tree } }
    evidence = { "branches" => tree, "formals" => (0...6).to_a }
    args = Array.new(6, "top").join(", ")
    check_pair render(BranchCertificates, evidence, {}, "(#{args}) -> ::String"),
               render(BranchCertificates, evidence, {}, "(#{args}) -> ::Integer")
  end

  def test_tuple
    items = Array.new(60, { "type" => "::String" })
    observed = { "arity" => 0, "items" => items }
    signature = "() -> [#{Array.new(60, '::String').join(', ')}]"
    check_pair render(DependencyTupleCertificates, { "tuple" => true }, observed, signature),
               render(DependencyTupleCertificates, { "tuple" => true }, observed, signature.sub("String", "Integer"))
  end

  def test_record
    observed = { "arity" => 0, "fields" => { LONG => { "type" => "::String" } } }
    check_pair render(DependencyRecordCertificates, { "record" => true }, observed, "() -> { #{LONG}: ::String }"),
               render(DependencyRecordCertificates, { "record" => true }, observed, "() -> { stamp: ::String }")
  end

  def test_local
    flow = { "writes" => [{ "target" => LONG, "source" => { "type" => "::String" } }], "output" => { "local" => LONG } }
    observed = { "flow" => flow, "formals" => [] }
    check_pair render(LocalReturnCertificates, { "flow" => true }, observed, "() -> ::String"),
               render(LocalReturnCertificates, { "flow" => true }, observed, "() -> ::Integer")
  end

  def test_index
    indexed = { "writes" => [], "output" => { "local" => LONG, "index" => 0 }, "index" => 0 }
    observed = { "indexed" => indexed, "formals" => [LONG] }
    signature = "[A] (::Array[A]) -> A?"
    check_pair render(IndexedCertificates, { "indexed" => true }, observed, signature),
               render(IndexedCertificates, { "indexed" => true }, observed.merge("indexed" => indexed.merge("index" => 1)), signature)
  end

  def status
    { "gem" => "shop", "file" => "parcel.rb", "line" => 1, "method_sha256" => "shop", "rack" => "shop",
      "table" => { "ok" => 200, RailsStatusContract::TARGET => 422, LONG => 201 },
      "obsolete" => {}, "symbols" => [], "convertible" => [] }
  end

  def test_status_keys
    names = status.fetch("table").keys
    check_pair StatusCodeContract.certificate(status, names), StatusCodeContract.certificate(status, names.drop(1))
  end

  def test_head_keys
    names = [RailsStatusContract::ALIAS, *status.fetch("table").keys]
    literals = { "ActionDispatch::Response.rack_status_code" => names, "ActionController::Head#head" => names }
    check_pair RailsStatusContract.certificate(status, literals),
               RailsStatusContract.certificate(status, literals.merge("ActionController::Head#head" => names.drop(1)))
  end
end

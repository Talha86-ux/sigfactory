# frozen_string_literal: true

# Holds the form of a conformance to what a contract leans on: a case
# that differs, a case with no input, and an input with no case each stop
# it, and facts reach the contract only from a run on the files the
# contract stands on. Each test runs a made-up conformance in a process of
# its own, with no application.

require "minitest/autorun"
require "digest"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class ConformanceTest < Minitest::Test
  FORM = File.expand_path("conformance", __dir__)

  # What a made-up conformance printed, and whether it ended well.
  def run_conformance(body, cases: nil, plan: nil, keywords: "")
    Dir.mktmpdir do |folder|
      script = File.join(folder, "stamp_conformance.rb")
      File.write(script, <<~RUBY)
        require #{FORM.inspect}
        Contracts::Conformance.run("stamp", application: false#{keywords}) do |check|
        #{body}
        end
      RUBY
      arguments = []
      { "--cases" => cases, "--plan" => plan && JSON.generate(plan) }.each do |flag, text|
        next unless text
        File.write(File.join(folder, flag.delete("-")), text)
        arguments.push(flag, File.join(folder, flag.delete("-")))
      end
      printed, errors, status = Open3.capture3(RbConfig.ruby, script, *arguments)
      [status.success?, printed, errors]
    end
  end

  CASES = <<~'RUBY'
    check.cases("short text" => "ink", "blank" => "") { |_key, text| text.empty? ? "empty" : "kept #{text.size}" }
  RUBY

  def test_cases_that_match_are_counted
    passed, printed, = run_conformance(CASES + %(check.holds("a string has a size") { "ink".size == 3 }\n), cases: "short text kept 3\nblank empty\n")
    assert passed
    assert_equal({ "seen" => {}, "checks" => 3 }, JSON.parse(printed))
  end

  def test_an_answer_that_differs_stops_the_run
    passed, _, errors = run_conformance(CASES, cases: "short text kept 4\nblank empty\n")
    refute passed
    assert_includes errors, "short text: kept 3, and the model says kept 4"
  end

  def test_a_case_with_no_input_stops_the_run
    passed, _, errors = run_conformance(CASES, cases: "short text kept 3\nblank empty\nlong text kept 9\n")
    refute passed
    assert_includes errors, %(no input for the case "long text kept 9")
  end

  def test_an_input_with_no_case_stops_the_run
    passed, _, errors = run_conformance(CASES, cases: "short text kept 3\n")
    refute passed
    assert_includes errors, "The model printed no case for blank"
  end

  def test_a_fact_that_does_not_hold_stops_the_run
    passed, _, errors = run_conformance(%(check.holds("ink is empty") { "ink".empty? }\n))
    refute passed
    assert_includes errors, "it does not hold that ink is empty"
  end

  def test_a_table_needs_a_database_in_memory
    passed, _, errors = run_conformance("check.table(:stamps) { |t| t.string :code }\n")
    refute passed
    assert_includes errors, "did not ask for a database in memory"
  end

  def test_facts_need_a_plan
    passed, _, errors = run_conformance("check.saw(size: 3)\n")
    refute passed
    assert_includes errors, "plan: :required"
    passed, _, errors = run_conformance("check.saw(size: 3)\n", keywords: ", plan: :required")
    refute passed
    assert_includes errors, "got no plan"
  end

  # The one gem every Ruby process has loaded, to stand for a gem of the plan.
  LOADED = Gem.loaded_specs.fetch("json")
  FILE = "lib/json.rb"

  def plan(sha256)
    { "lock" => "0" * 64, "sources" => { FILE => { "gem" => LOADED.full_name, "sha256" => sha256 } } }
  end

  def test_facts_come_with_the_plan_they_were_seen_on
    held = plan(Digest::SHA256.file(File.join(LOADED.full_gem_path, FILE)).hexdigest)
    passed, printed, errors = run_conformance(%(require "json"\ncheck.saw(size: 3)\n), plan: held, keywords: ", plan: :required")
    assert passed, errors
    assert_equal held.merge("seen" => { "size" => 3 }, "checks" => 0), JSON.parse(printed)
  end

def test_the_evidence_of_the_files_comes_from_the_plan
  held = plan(Digest::SHA256.file(File.join(LOADED.full_gem_path, FILE)).hexdigest)
  held["sources"][FILE]["stamp"] = "ink"
  passed, printed, errors = run_conformance(%(check.saw(stamp: check.sources.fetch("#{FILE}").fetch("stamp"))\n), plan: held, keywords: ", plan: :required")
  assert passed, errors
  assert_equal({ "stamp" => "ink" }, JSON.parse(printed).fetch("seen"))
  passed, _, errors = run_conformance("check.sources\n")
  refute passed
  assert_includes errors, "plan: :required"
end

  def test_another_loaded_file_runs_nothing
    passed, printed, = run_conformance(%(raise "ran"\n), plan: plan("f" * 64), keywords: ", plan: :required")
    assert passed
    assert_equal({ "unresolved" => "#{FILE} of #{LOADED.full_name} differs from the locked archive" }, JSON.parse(printed))
  end

  def test_a_gem_the_bundle_does_not_hold_runs_nothing
    absent = { "lock" => "0" * 64, "sources" => { FILE => { "gem" => "parcel_post-1.0.0", "sha256" => "f" * 64 } } }
    passed, printed, = run_conformance(%(raise "ran"\n), plan: absent, keywords: ", plan: :required")
    assert passed
    assert_equal({ "unresolved" => "the bundle holds no parcel_post-1.0.0" }, JSON.parse(printed))
  end

  def test_an_unresolved_plan_runs_nothing
    passed, printed, = run_conformance(%(raise "ran"\n), plan: { "unresolved" => "missing matching source of parcel_post" }, keywords: ", plan: :required")
    assert passed
    assert_equal({ "unresolved" => "missing matching source of parcel_post" }, JSON.parse(printed))
  end
end

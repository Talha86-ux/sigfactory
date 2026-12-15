# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "measure"

class MeasureTest < Minitest::Test
  def tree(files)
    Dir.mktmpdir do |dir|
      files.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
        File.write(File.join(dir, path), text)
      end
      yield dir
    end
  end

  def test_a_model_is_certified_when_a_script_writes_a_lean_file_that_imports_it
    files = {
      "lean/Kept.lean" => "theorem a : 1 = 1 := rfl\nlemma b : 2 = 2 := rfl\n",
      "lean/Run.lean" => "def main : IO Unit := pure ()\n",
      "lean/Alone.lean" => "theorem c : True := trivial -- sorry is a word here\n",
      "web/kept_certificates.rb" => %(lines = ["import Kept"]\n),
      "check.sh" => "lean lean/Alone.lean\nlean --run lean/Run.lean | ruby web/run_conformance.rb\n",
      "web/kept_certificates_test.rb" => %(# import Alone\n),
      # A file outside the folders that names a folder's model does not grade it.
      "contracts/shapes/plain_reader/PlainReader.lean" => "theorem d : True := trivial\n",
      "contracts/shapes/plain_reader/plain_reader.rb" => contract("PlainReader"),
      "web/plain_certificates.rb" => %(lines = ["import PlainReader"]\n)
    }
    tree(files) do |dir|
      lean = Metrics.lean(dir)
      assert_equal({ "Alone" => "modeled", "Kept" => "certified", "PlainReader" => "modeled", "Run" => "conformed" }, lean[:by_model])
      assert_equal 4, lean[:theorems]
      assert_equal 1, lean[:sorry]
      assert_equal({ "modeled" => 2, "conformed" => 1, "certified" => 1 }, lean[:stages])
    end
  end

  # The source of a folder contract named by its constant. The folder lies
  # in a temporary tree, so it requires the form by its full path.
  def contract(constant, certify: false, observed_by: nil, certifies_with: nil)
    <<~RUBY
      require #{File.expand_path('../contracts/contract.rb', __dir__).dump}
      module Contracts
        class #{constant} < Contract
          about "A made-up contract."
          #{"observed_by #{observed_by.dump}" if observed_by}
          #{"certifies_with #{certifies_with.dump}" if certifies_with}
          def self.write(page) = nil
          #{'def self.certify(lean, report, signatures) = nil' if certify}
        end
      end
    RUBY
  end

  def test_a_folder_contract_is_graded_by_its_folder_and_its_head
    files = {
      # A certify: certified, with no file that imports the model.
      "contracts/gems/parcel_post/stamp_seal/StampSeal.lean" => "def main : IO Unit := pure ()\n",
      "contracts/gems/parcel_post/stamp_seal/stamp_seal.rb" => contract("StampSeal", certify: true, observed_by: "stamp_seal_conformance"),
      "contracts/gems/parcel_post/stamp_seal/stamp_seal_conformance.rb" => "",
      # A conformance that runs the cases the model prints: conformed.
      "contracts/shapes/bowl_cases/BowlCases.lean" => "def main : IO Unit := pure ()\n",
      "contracts/shapes/bowl_cases/bowl_cases.rb" => contract("BowlCases", observed_by: "bowl_cases_conformance"),
      "contracts/shapes/bowl_cases/bowl_cases_conformance.rb" => "",
      # A conformance, and a model that prints no cases: modeled.
      "contracts/shapes/bowl_facts/BowlFacts.lean" => "theorem e : True := trivial\n",
      "contracts/shapes/bowl_facts/bowl_facts.rb" => contract("BowlFacts", observed_by: "bowl_facts_conformance"),
      "contracts/shapes/bowl_facts/bowl_facts_conformance.rb" => "",
      # No model: nothing to grade. Its certificate uses the model of
      # bowl_facts, which keeps the stage of its own folder.
      "contracts/shapes/bowl_bare/bowl_bare.rb" => contract("BowlBare", certify: true, certifies_with: "bowl_facts")
    }
    tree(files) do |dir|
      lean = Metrics.lean(dir)
      assert_equal({ "BowlCases" => "conformed", "BowlFacts" => "modeled", "StampSeal" => "certified" }, lean[:by_model])
      assert_equal 3, lean[:models]
    end
  end

  def test_the_flat_layout_before_the_areas_still_counts
    tree("Old.lean" => "theorem a : True := trivial\n", "old_certificates.rb" => "import Old\n") do |dir|
      assert_equal({ "Old" => "certified" }, Metrics.lean(dir)[:by_model])
    end
  end

  def test_a_feature_counts_its_calls_in_app_and_lib_by_name
    app = {
      "app/controllers/a.rb" => "class A\n  def show = head(:ok)\n  def back = redirect_to(root_path)\nend\n",
      "lib/b.rb" => "head :no_content\nfoo_url\n",
      "test/c.rb" => "head :ok\n"
    }
    tree(app) do |target|
      rows = Metrics.features("writebook", target, Metrics.lean[:by_model])
      by = rows[:by_feature]
      assert_equal({ calls: 2, stage: "target" }, by.fetch("status_codes"))
      assert_equal({ calls: 2, stage: "target" }, by.fetch("route_helpers"))
      assert_equal 0, by.fetch("render")[:calls]
      assert_equal rows[:stages].values.sum, rows[:used]
    end
  end

  def test_a_feature_that_names_a_missing_model_is_refused
    tree("app/a.rb" => "head :ok\n") do |target|
      error = assert_raises(RuntimeError) { Metrics.features("writebook", target, {}) }
      assert_match(/no lean\//, error.message)
    end
  end

  def portable_run(dir, name, rails:, errors:, untyped:, questions: [])
    folder = File.join(dir, name)
    FileUtils.mkdir_p(File.join(folder, "evidence"))
    File.write(File.join(folder, "gems.json"), JSON.generate(gems: [{ id: "railties-#{rails}" }]))
    File.write(File.join(folder, "evidence", "questions.jsonl"), questions.join) unless questions.empty?
    # The last stage is read, and its errors each once: the diagnostics
    # repeat one error, which `distinct` counts once.
    error = { path: "app/a.rb", line: 1, column: 0, id: "E", message: "m", severity: "error" }
    File.write(File.join(folder, "portable.json"), JSON.generate(
      generated: { distinct: { warning: 9, error: 99 }, distinct_untyped: 999, diagnostics: [] },
      with_application: { distinct: { warning: 1, error: errors }, distinct_untyped: untyped, diagnostics: [error, error] },
      summary: { files: 1 }))
    folder
  end

  def test_a_bump_compares_the_last_stage_of_the_two_locks
    Dir.mktmpdir do |dir|
      pinned = portable_run(dir, "pinned", rails: "7.0.1", errors: 10, untyped: 40)
      same = portable_run(dir, "same", rails: "7.0.0", errors: 10, untyped: 40, questions: ["{\"key\":\"a\",\"digest\":\"d\",\"observers\":{}}\n"] * 2)
      worse = portable_run(dir, "worse", rails: "7.0.0", errors: 12, untyped: 43)
      kept = Metrics.bump(Metrics.portable_run(pinned), Metrics.portable_run(same))
      assert_equal ["7.0.1", "7.0.0", 0, 0, 1.0, 1], kept.values_at(:from, :to, :untyped_added, :errors_added, :stayed_typed).push(kept.dig(:moved, :questions))
      lost = Metrics.bump(Metrics.portable_run(pinned), Metrics.portable_run(worse))
      assert_equal [3, 2, nil], lost.values_at(:untyped_added, :errors_added, :stayed_typed)
    end
  end

  def test_type_counts_read_only_app_and_lib
    tree("stats.csv" => "Target,File,Status,Typed calls,Untyped calls,All calls,Typed %\napp,app/a.rb,success,3,1,4,75\napp,lib/b.rb,error,2,2,5,40\ntest,test/c.rb,success,9,9,18,50\n") do |dir|
      assert_equal({ files: 2, unread: 1, typed: 5, untyped: 3, all: 9 }, Metrics.types(File.join(dir, "stats.csv")))
    end
  end

  FOLD = "paper-1.1.0 lib/paper/sheet.rb Paper::Sheet#fold@0"
  CREASE = "paper-1.1.0 lib/paper/sheet.rb Paper::Sheet#crease@0"
  TEAR = "paper-1.1.0 lib/paper/sheet.rb Paper::Sheet#tear@0"

  # An invented gem, paper, on a lock where fold has a body nobody read
  # that fold_conformance ran, and crease and tear have reviewed bodies.
  def test_each_contract_gets_the_grade_its_weakest_method_and_its_plan_give
    require_relative "../dependencies/method_review"
    digests = { FOLD => "d" * 64, CREASE => "c" * 64, TEAR => "e" * 64 }
    lock = { CREASE => { "reviewed" => { "c" * 64 => "note" } }, TEAR => { "reviewed" => { "e" * 64 => "note" } },
             FOLD => { "reviewed" => { "a" * 64 => "the body of 1.0" } } }
    observed = [
      MethodReview::Observed.new(contract: "paper/creased.rb", conformances: nil, methods: [CREASE], ran: []),
      MethodReview::Observed.new(contract: "paper/folded.rb", conformances: ["fold_conformance"], methods: [CREASE, FOLD], ran: [CREASE, FOLD]),
      MethodReview::Observed.new(contract: "paper/torn.rb", conformances: ["tear_conformance"], methods: [TEAR], ran: [TEAR]),
      MethodReview::Observed.new(contract: "paper/unread.rb", conformances: nil, methods: [FOLD], ran: [])
    ]
    reasons = { "paper/torn.rb" => "no locked scissors" }
    Dir.mktmpdir do |folder|
      File.write(File.join(folder, "fold_conformance.closure"), "#{FOLD} #{'d' * 64}\n#{CREASE} #{'c' * 64}\n")
      question = { key: FOLD, digest: "d" * 64, gem: "paper-1.1.0", markers: ["halves = size / 2"], observers: { "paper/folded.rb" => ["fold_conformance"] } }
      File.write(File.join(folder, "questions.jsonl"), "#{JSON.generate(question)}\n")
      result = Metrics.graded(observed, digests, lock, EvidenceCheck.of(folder), reasons)
      assert_equal [["paper/torn.rb", "stopped", "no locked scissors"],
                    ["paper/unread.rb", "stopped", "a body it reads was not read and stands on no conformance"],
                    ["paper/folded.rb", "conformance", nil],
                    ["paper/creased.rb", "reviewed", nil]],
                   result[:contracts].map { _1.values_at(:contract, :grade, :reason) }
      assert_equal({ "stopped" => 2, "conformance" => 1, "reviewed" => 1 }, result[:grades])
      # fold, crease and tear, each once. A method needs no reader only when
      # every contract that reads it has a conformance that ran it: creased and
      # unread name none, so of the three only tear.
      assert_equal 3, result[:reached]
      assert_equal 1, result[:run_by_conformance]
      assert_equal({ contract: "paper/folded.rb", grade: "conformance", reason: nil, reached: 2, run_by_conformance: 2, conformances: ["fold_conformance"] },
                   result[:contracts][2])
    end
  end

  def test_a_contract_finds_its_plan_where_the_portable_check_writes_it
    script = <<~'SH'
      bundle exec ruby verification/web/portable_cookies.rb "$app/Gemfile.lock" "$cache" > "$output/cookie_plan.json"
      bundle exec ruby verification/testing/portable_capybara.rb \
        "$app/Gemfile.lock" "$cache" > "$output/capybara_plan.json"
      ( conformance "$root"/verification/web/cookie_conformance.rb "$output/cookie_plan.json" ) > "$output/cookie_observations.json"
    SH
    tree("portable_check.sh" => script) do |dir|
      assert_equal({ "web/portable_cookies.rb" => "cookie_plan.json", "testing/portable_capybara.rb" => "capybara_plan.json" },
                   Metrics.plans(File.join(dir, "portable_check.sh")))
    end
    assert_equal "queries/portable_model_queries.rb", Metrics.plans.key("model_query_plan.json"), "the real script"
  end
end

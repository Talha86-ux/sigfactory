# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "numbers"
require_relative "run_folder"

# The KPIs of a recorded run: every group, each number from the file the
# run wrote, and null with the reason where the run has none.
class KpiTest < Minitest::Test
  TRUST = { "shipped_contracts" => 2 }.freeze

  def record(dir)
    FileUtils.mkdir_p(["#{dir}/own", "#{dir}/renamable", "#{dir}/parcels/sig/hand", "#{dir}/parcels/sig/sigfactory", "#{dir}/parcels/app/models",
                       "#{dir}/parcels/vendor/bundle", "#{dir}/parcels/lib/tasks"])
    File.write("#{dir}/own/check-before.jsonl", "#{JSON.generate("path" => "app/models/crate.rb", "line" => 2, "id" => "Ruby::NoMethod")}\n")
    File.write("#{dir}/own/summary.json", JSON.generate("untyped_roots" => {}, "defs_in_checked_files" => 9, "methods_typed" => 4, "ivars" => 3,
                                                        "ivars_typed" => 1, "untyped_calls" => [40, 31], "check_lines" => [1, 3]))
    File.write("#{dir}/renamable/verdicts.jsonl", 10.times.map { |i| JSON.generate(["Parcel#wrap_#{i}", i < 6, []]) }.join("\n"))
    File.write("#{dir}/renamable/summary.json", JSON.generate("asked" => 10, "renamable" => 4, "renamable_with_other_assumptions" => 2,
                                                              "refused" => 4, "tydy_failed" => 0, "groups" => { "no_type" => 3, "fixed" => 1 },
                                                              "fixed_names" => 3, "free_renamable" => 5,
                                                              "refused_by_reason" => { "the receiver is untyped, so the call may reach _" => 3 }))
    File.write("#{dir}/renamable/refusal_sets.json", JSON.generate("freed_if_one_kind_went_away" => { "no type" => 2 }))
    File.write("#{dir}/renamable/calls.json", JSON.generate("files" => [{ "path" => "app/models/crate.rb", "status" => "typed" },
                                                                         { "path" => "lib/tasks/ship.rake", "status" => "unread" }]))
    File.write("#{dir}/parcels/sig/hand/crate.rbs", "# Written by hand\nclass Crate\n\n  def weight: () -> Integer\nend\n")
    File.write("#{dir}/parcels/sig/sigfactory/crate.rbs", "class Crate\nend\n")
    %w[app/models/crate.rb lib/tasks/ship.rake vendor/bundle/gem.rb].each { File.write("#{dir}/parcels/#{_1}", "") }
    RunFolder.write("#{dir}/run", last: [RunFolder.error("app/models/crate.rb", 2, "m")], untyped: 12).tap do |output|
      File.write("#{output}/stages.tsv", "prepare archives\t1.25\nconformance cookies\t40.5\njob: rename\t300.0\n")
    end
  end

  def kpi_of(dir, output, status: 0, gem: 0, renamable: 0)
    document = Numbers.measured(target: "parcels", output:, status:, sigfactory: "a" * 40, started: "2026-12-15T13:00:00Z",
                                gem: { folder: "#{dir}/own", status: gem }, renamable: { folder: "#{dir}/renamable", status: renamable })
    Kpi.of(document, renamable: "#{dir}/renamable", target_dir: "#{dir}/parcels", trust: TRUST, finished: Time.utc(2026, 12, 15, 13, 10))
  end

  def test_every_group_from_the_recorded_run
    Dir.mktmpdir do |dir|
      kpi = kpi_of(dir, record(dir))
      assert_equal 1, kpi["version"]
      assert_equal({ "methods" => 10, "fixed_names" => 3, "renamable" => 6, "free_renamable" => 5, "share_of_all" => 0.6,
                     "share_of_free" => 0.7143, "goal_share_of_free" => 0.9 }, kpi["rename"])
      assert_equal [nil, 1, 3], kpi["check"].values_at("lines", "switches_off", "types_from_bodies")
      assert_equal %w[asks false lines places real ungraded unsure], kpi["check"]["reasons"].keys.sort, "the graded counts say why they are missing"
      assert_equal({ "signature_lines" => 3, "methods_typed" => 4 }, kpi["hand_written"], "only the app's own lines, without comments")
      assert_equal({ "methods" => 9, "methods_typed" => 4, "ivars" => 3, "ivars_typed" => 1, "untyped_calls" => 31 }, kpi["types"])
      assert_equal 4, kpi["refusals"]["refused"]
      assert_equal({ "no type" => 2 }, kpi["refusals"]["freed_if_one_kind_went_away"])
      assert_equal [2, 1], kpi["read"].values_at("ruby_files", "ruby_files_read"), "vendor holds no code of the app"
      assert_equal TRUST, kpi["trust"]
      assert_equal [41.8, 600], kpi["speed"].values_at("stage_seconds", "job_seconds"), "the job's own steps after run.sh are not run.sh's"
      assert_equal({ "run" => 0, "gem" => 0, "renamable" => 0 }, kpi["health"])
    end
  end

  # With both switches on, the places of the check by the ledger's
  # verdicts: a line that moved keeps its verdict, a changed line and a
  # line no one graded are ungraded.
  def test_the_check_with_both_switches_on_by_the_ledger
    Dir.mktmpdir do |dir|
      output = record(dir)
      File.write("#{dir}/parcels/app/models/crate.rb", "# moved\nclass Crate\n  def weight = grams.round\n  def size = volume\nend\n")
      before = { "path" => "app/models/crate.rb", "id" => "Ruby::NoMethod", "column" => 15 }
      entry = lambda do |message, line, verdict, lines|
        { "key" => Ledger.key(target: "parcels", path: "app/models/crate.rb", code: "Ruby::NoMethod", message:, line:, column: 15, lines:),
          "target" => "parcels", "verdict" => verdict }
      end
      graded_on = ["class Crate", "  def weight = grams.round", "  def size = volume", "end"]
      changed_on = ["# moved", "class Crate", "  def weight = grams.round", "  def size = bulk", "end"]
      ledger = [entry.("no grams", 2, "false", graded_on), entry.("no volume", 4, "real", changed_on)]
      diagnostics = [before.merge("line" => 3, "message" => "no grams"), before.merge("line" => 4, "message" => "no volume"),
                     before.merge("line" => 3, "message" => "no round")]
      document = Numbers.measured(target: "parcels", output:, status: 0, sigfactory: "a" * 40, started: nil,
                                  gem: { folder: "#{dir}/own", status: 0 }, renamable: nil)
      document["full_check"] = { "status" => 0, "lines" => 3, "places" => 3, "groups" => 0 }
      kpi = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check: diagnostics, ledger:)
      assert_equal({ "lines" => 3, "places" => 3, "real" => 0, "false" => 1, "unsure" => 0, "asks" => 0, "ungraded" => 2, "switches_off" => 1,
                     "types_from_bodies" => 3 }, kpi["check"])

      kpi = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check: diagnostics, ledger: nil)
      assert_equal [3, nil], kpi["check"].values_at("lines", "false")
      assert_equal Kpi::NO_LEDGER, kpi["check"]["reasons"]["false"]

      document["full_check"] = { "status" => 1 }
      kpi = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check: nil, ledger:)
      assert_equal Kpi::FULL_FAILED, kpi["check"]["reasons"]["lines"]
      assert_equal Kpi::TESTS_SWITCH, kpi["check_tests"]["reasons"]["lines"]
    end
  end

  # The tests' places are counted and graded as the app's are, under a
  # key of their own, and the app's count does not move with them.
  def test_the_tests_are_a_kpi_of_their_own
    Dir.mktmpdir do |dir|
      output = record(dir)
      FileUtils.mkdir_p("#{dir}/parcels/test")
      lines = ["class CrateTest", "  def test_weight = crate.grams", "end"]
      File.write("#{dir}/parcels/test/crate_test.rb", lines.join("\n") + "\n")
      place = { "path" => "test/crate_test.rb", "line" => 2, "column" => 26, "id" => "Ruby::NoMethod", "message" => "no grams" }
      ledger = [{ "key" => Ledger.key(target: "parcels", path: place["path"], code: place["id"], message: place["message"], line: 2, column: 26, lines:),
                  "target" => "parcels", "verdict" => "false" }]
      document = Numbers.measured(target: "parcels", output:, status: 0, sigfactory: "a" * 40, started: nil,
                                  gem: { folder: "#{dir}/own", status: 0 }, renamable: nil)
      document["full_check_tests"] = { "status" => 0, "lines" => 2, "places" => 2, "groups" => 0, "seconds" => 40 }
      tests = [place, place.merge("line" => 3, "message" => "no box")]
      kpi = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check_tests: tests, ledger:)
      assert_equal({ "lines" => 2, "places" => 2, "real" => 0, "false" => 1, "unsure" => 0, "asks" => 0, "ungraded" => 1 }, kpi["check_tests"])
      assert_equal Kpi::BOTH_SWITCHES, kpi["check"]["reasons"]["lines"]

      document["full_check_tests"] = { "status" => 1 }
      kpi = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check_tests: nil, ledger:)
      assert_equal Kpi::TESTS_FAILED, kpi["check_tests"]["reasons"]["lines"]
    end
  end

  # Everything on: the second rename's share and the app's and the tests'
  # check lines together, read from what the run already holds.
  def test_everything_on_joins_the_second_rename_and_both_checks
    Dir.mktmpdir do |dir|
      output = record(dir)
      File.open("#{output}/stages.tsv", "a") { _1.write("job: rename_tests\t20.5\njob: renamable_tests\t40.25\n") }
      document = Numbers.measured(target: "parcels", output:, status: 0, sigfactory: "a" * 40, started: nil,
                                  gem: { folder: "#{dir}/own", status: 0 }, renamable: nil)
      document["renamable_tests"] = { "status" => 0, "asked" => 12, "renamable" => 7, "renamable_with_other_assumptions" => 1,
                                      "fixed_names" => 2, "free_renamable" => 8 }
      document["full_check"] = { "status" => 0, "lines" => 3, "places" => 4, "groups" => 1 }
      document["full_check_tests"] = { "status" => 0, "lines" => 2, "places" => 2, "groups" => 0 }
      kpi = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check: [], full_check_tests: [], ledger: nil)
      on = kpi["everything_on"]
      assert_equal [12, 8, 0.8, 0.9], on.values_at("methods", "free_renamable", "share_of_free", "goal_share_of_free")
      assert_equal Kpi::ALL_ON, on["switches"]
      assert_equal [5, 6], on.values_at("check_lines", "check_places")
      assert_nil on["check_false"]
      assert_equal Kpi::NO_LEDGER, on["reasons"]["check_false"], "a verdict with no ledger on either side stays null"
      assert_equal 60.8, on["seconds"]
      assert_equal Kpi::NO_DB, on["reasons"]["check_db"]

      document["renamable_tests"] = { "status" => 2 }
      on = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST, full_check: [], full_check_tests: [], ledger: nil)["everything_on"]
      assert_nil on["share_of_free"]
      assert_equal Kpi::TESTS_RENAME_FAILED, on["reasons"]["share_of_free"]
      document.delete("renamable_tests")
      on = Kpi.of(document, renamable: nil, target_dir: "#{dir}/parcels", trust: TRUST)["everything_on"]
      assert_equal Kpi::TESTS_RENAME, on["reasons"]["free_renamable"]
      assert_equal Kpi::FULL_FAILED, on["reasons"]["check_lines"], "a check whose diagnostics the run lost"
    end
  end

  # Every KPI is there in every run, as a number or as null with a reason.
  def test_a_missing_number_is_null_with_its_reason
    Dir.mktmpdir do |dir|
      output = record(dir)
      [kpi_of(dir, output), kpi_of(dir, output, gem: 5, renamable: 3), kpi_of(dir, output, status: 1)].each do |kpi|
        kpi.except("version", "trust", "health").each do |group, values|
          values.each do |key, value|
            next unless value.nil?

            assert values.fetch("reasons", {})[key], "#{group}.#{key} is null with no reason"
          end
        end
      end
      failed = kpi_of(dir, output, status: 1)
      assert_equal Kpi::FAILED, failed["rename"]["reasons"]["share_of_free"]
      assert_equal 1, failed["health"]["run"]
      assert_equal Kpi::GEM_FAILED, kpi_of(dir, output, gem: 5)["types"]["reasons"]["methods_typed"]
    end
  end

  def test_an_older_summary_says_which_count_it_lacks
    Dir.mktmpdir do |dir|
      output = record(dir)
      summary = JSON.parse(File.read("#{dir}/renamable/summary.json")).except("fixed_names", "free_renamable")
      File.write("#{dir}/renamable/summary.json", JSON.generate(summary))
      assert_equal "the run's summary has no fixed_names, free_renamable", kpi_of(dir, output)["rename"]["reasons"]["share_of_free"]
    end
  end

  def test_trust_reads_the_checkout
    trust = Kpi.trust(Numbers::ROOT)
    assert_operator trust["shipped_contracts"], :>, 0
    assert_operator trust["lean_theorems"], :>, 0
    assert_equal trust["shipped_contracts"], trust["shipped_contracts_by_gem"].values.sum, "each shipped contract names its gem"
    assert_equal trust["lean_theorems"], trust["lean_theorems_by_part"].values.sum, "each theorem is in one part"
    assert_includes trust["lean_theorems_by_part"].keys, "lean"
    assert_equal %w[marker unclaimed undeclared unobserved], trust["premises"].keys
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "open3"
require_relative "numbers"
require_relative "keep_runs"
require_relative "run_folder"

class NumbersTest < Minitest::Test
  FIRST = RunFolder.error("app/models/parcel.rb", 9, "Type `(::Integer | nil)` does not have method `zero?`")
  SECOND = RunFolder.error("app/models/crate.rb", 2, "Cannot pass a value of type `::String`", id: "Ruby::ArgumentTypeMismatch")
  WARNING = RunFolder.error("app/models/crate.rb", 5, "Cannot find the declaration of constant: `Stamp`", severity: "warning")

  def numbers(output, status: 0) = Numbers.of(target: "parcels", output:, status:, sigfactory: "a" * 40, started: "2026-12-15T13:37:00Z")

  def test_the_errors_of_the_last_stage_by_id_and_each_with_its_place
    Dir.mktmpdir do |dir|
      document = numbers(RunFolder.write("#{dir}/run", last: [FIRST, SECOND, WARNING], earlier: [FIRST], untyped: 37))
      assert_equal "with_candidates", document["stage"]
      assert_equal 2, document["errors"]
      assert_equal({ "Ruby::ArgumentTypeMismatch" => 1, "Ruby::NoMethod" => 1 }, document["errors_by_id"])
      assert_equal 37, document["untyped_calls"]
      assert_equal [%w[app/models/crate.rb 2], %w[app/models/parcel.rb 9]], document["lines"].map { [_1["path"], _1["line"].to_s] }
      assert_equal "Cannot pass a value of type `::String`", document["lines"].first["message"]
      assert_equal 0, document["status"]
      assert_nil document["log"]
    end
  end

  # A failed run says so and keeps its log, and holds no count that a
  # reader could take for zero.
  def test_a_failed_run_has_no_numbers
    Dir.mktmpdir do |dir|
      File.write("#{dir}/run.log", (1..30).map { "line #{_1}" }.join("\n"))
      document = numbers("#{dir}/run", status: 1)
      assert_equal 1, document["status"]
      assert_equal (11..30).map { "line #{_1}" }, document["log"]
      refute document.key?("errors")
      refute document.key?("untyped_calls")
    end
  end

  # The gem run on a copy of the target: each line of its check, and what
  # writing the result types of the app's own methods would change.
  def test_the_gem_run_says_its_check_lines_and_the_own_results
    Dir.mktmpdir do |dir|
      Dir.mkdir("#{dir}/own")
      line = { "path" => "app/models/crate.rb", "line" => 2, "column" => 4, "severity" => "error", "id" => "Ruby::NoMethod", "message" => "m" }
      File.write("#{dir}/own/check-before.jsonl", [line, line.merge("severity" => "warning", "id" => "Ruby::FallbackAny")].map { JSON.generate(_1) }.join("\n") + "\n")
      roots = { "nodes" => { "send" => 17 }, "sends" => { "::Shop#parcel" => 17 } }
      File.write("#{dir}/own/summary.json", JSON.generate("untyped_roots" => roots, "defs_in_checked_files" => 9, "methods_typed" => 4, "ivars" => 3, "ivars_typed" => 1,
                                                          "untyped_calls" => [40, 31], "check_lines" => [2, 5]))
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      gem = Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, gem: { folder: "#{dir}/own", status: 0 })["gem"]
      assert_equal 2, gem["check_lines"]
      assert_equal({ "Ruby::FallbackAny" => 1, "Ruby::NoMethod" => 1 }, gem["check_lines_by_id"])
      assert_equal 40, gem["untyped_calls"]
      assert_equal roots, gem["untyped_roots"]
      assert_equal line, gem["lines"].first
      assert_equal({ "methods" => 9, "methods_typed" => 4, "ivars" => 3, "ivars_typed" => 1, "untyped_calls" => 31, "check_lines" => 5 }, gem["own_results"])
      document = Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, gem: { folder: "#{dir}/own", status: 0 })
      KeepRuns.keep("#{dir}/kept", "2026-12-15T0300Z-abcdef0", [document])
      assert_includes File.read("#{dir}/kept/README.md"), "| 1 errors, 12 untyped; gem 2 lines, 40 untyped, methods 4/9, ivars 1/3 |"
    end
  end

  # gamma_split.rb's counts, under own_results.rb's folder, reach the KPIs;
  # without them the KPI says why.
  def test_the_split_of_the_typed_methods_by_their_hypotheses
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/own/gamma")
      File.write("#{dir}/own/check-before.jsonl", "")
      File.write("#{dir}/own/summary.json", JSON.generate("untyped_roots" => {}, "defs_in_checked_files" => 9, "methods_typed" => 4, "ivars" => 3, "ivars_typed" => 1,
                                                          "untyped_calls" => [40, 31], "check_lines" => [2, 5]))
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      of = -> { Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, gem: { folder: "#{dir}/own", status: 0 }) }
      assert_match(/gamma_split/, of.call.dig("kpi", "gamma", "reasons", "unconditional"))

      File.write("#{dir}/own/gamma/split.json", JSON.generate("measure" => "gem", "hypotheses" => 99, "methods_typed" => 4, "unconditional" => 3,
                                                               "conditional" => 1, "typed_only_withdrawn" => [], "methods" => {}))
      assert_equal({ "methods_typed" => 4, "unconditional" => 3, "conditional" => 1, "hypotheses" => 99, "typed_only_withdrawn" => 0 }, of.call.dig("kpi", "gamma"))
    end
  end

  # The count of the typed slots, under own_results.rb's folder, reaches the
  # KPIs with only the keys the page reads; without it the KPI says why.
  def test_the_typed_slots_by_kind_and_by_cause
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p("#{dir}/own/slots")
      File.write("#{dir}/own/check-before.jsonl", "")
      File.write("#{dir}/own/summary.json", JSON.generate("untyped_roots" => {}, "defs_in_checked_files" => 9, "methods_typed" => 4, "ivars" => 3, "ivars_typed" => 1,
                                                          "untyped_calls" => [40, 31], "check_lines" => [2, 5]))
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      of = -> { Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, gem: { folder: "#{dir}/own", status: 0 }) }
      assert_match(/typed slots/, of.call.dig("kpi", "slots", "reasons", "total"))

      kinds = { "results" => { "total" => 9, "typed" => 4, "extra" => 1 }, "parameters" => { "total" => 6, "typed" => 2 },
                "ivars" => { "total" => 3, "typed" => 1 } }
      File.write("#{dir}/own/slots/slots.json", JSON.generate("total" => 18, "typed" => 7, "by_kind" => kinds,
                                                              "gamma" => { "unconditional" => 5, "conditional" => 2 },
                                                              "causes" => [{ "cause" => "Redefined", "untyped" => 6, "freed_alone" => 4, "slots" => ["A#a"] }]))
      assert_equal({ "total" => 18, "typed" => 7,
                     "by_kind" => { "results" => { "total" => 9, "typed" => 4 }, "parameters" => { "total" => 6, "typed" => 2 }, "ivars" => { "total" => 3, "typed" => 1 } },
                     "gamma" => { "unconditional" => 5, "conditional" => 2 },
                     "causes" => [{ "cause" => "Redefined", "untyped" => 6, "freed_alone" => 4 }] }, of.call.dig("kpi", "slots"))

      File.write("#{dir}/own/slots/slots.json", JSON.generate("total" => 18, "typed" => 7, "by_kind" => kinds, "gamma" => nil,
                                                              "reasons" => { "gamma" => "no split yet" }, "causes" => []))
      assert_nil of.call.dig("kpi", "slots", "gamma")
      assert_equal "no split yet", of.call.dig("kpi", "slots", "reasons", "gamma"), "the counts stand without the split"
      assert_equal 7, of.call.dig("kpi", "slots", "typed")
    end
  end

  def test_a_failed_gem_run_has_no_numbers
    Dir.mktmpdir do |dir|
      File.write("#{dir}/own.log", "bundle failed\n")
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      gem = Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, gem: { folder: "#{dir}/own", status: 5 })["gem"]
      assert_equal({ "status" => 5, "log" => ["bundle failed"] }, gem)
    end
  end

  def test_the_renamable_methods_of_the_run
    Dir.mktmpdir do |dir|
      Dir.mkdir("#{dir}/renamable")
      File.write("#{dir}/renamable/summary.json", JSON.generate("asked" => 10, "renamable" => 4, "renamable_with_other_assumptions" => 2, "refused" => 4,
                                                                 "tydy_failed" => 0, "refused_by_reason" => { "the receiver is untyped, so the call may reach _" => 4 }))
      File.write("#{dir}/renamable/time.txt", "10 methods in 7 seconds\n")
      Dir.mkdir("#{dir}/renamable/tests")
      %w[renamable renamable/tests].each do |folder|
        File.write("#{dir}/#{folder}/verdicts.jsonl", 10.times.map { |i| JSON.generate(["Parcel#wrap_#{i}", i < 6, []]) }.join("\n"))
      end
      File.write("#{dir}/renamable/tests/status", "0\n")
      File.write("#{dir}/renamable/tests/summary.json", JSON.generate("asked" => 10, "fixed_names" => 4, "free_renamable" => 5))
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      document = Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, renamable: { folder: "#{dir}/renamable", status: 0 })
      assert_equal 0, document["renamable"]["status"]
      assert_equal 7, document["renamable"]["seconds"]
      assert_equal 4, document["renamable"]["refused_by_reason"]["the receiver is untyped, so the call may reach _"]
      KeepRuns.keep("#{dir}/kept", "2026-12-15T0300Z-abcdef0", [document])
      assert_includes File.read("#{dir}/kept/README.md"), "| 1 errors, 12 untyped; renamable 6/10 |"
      refute JSON.parse(File.read("#{dir}/kept/index.json")).first["targets"]["parcels"]["renamable"].key?("refused_by_reason")
      document["renamable"].merge!("fixed_names" => 3, "free_renamable" => 5, "template_lines" => 8)
      document["comparison"] = { "templates" => document["renamable"].merge("template_lines" => 7, "checked_templates" => 4, "compiled_templates" => 5) }
      KeepRuns.keep("#{dir}/kept", "2026-12-15T0400Z-abcdef1", [document])
      assert_includes File.read("#{dir}/kept/README.md"), "renamable 6/10; free names 5/7; template refusals 8; free with tests 5/6; with templates 6/10, template refusals 7, checked 4/5"
      File.write("#{dir}/renamable/tests/status", "2\n")
      failed = Numbers.of(target: "parcels", output:, status: 0, sigfactory: "a" * 40, renamable: { folder: "#{dir}/renamable", status: 0 })
      refute failed.fetch("renamable_tests").key?("free_renamable")
      assert_includes KeepRuns.cell(KeepRuns.row(document.merge(failed.slice("renamable_tests")))), "rename with tests failed (exit 2)"
    end
  end

  def test_the_command_reads_each_folder_with_its_status
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      File.write("#{dir}/renamable.log", "tydy failed\n")
      out = IO.popen(["ruby", File.join(__dir__, "numbers.rb"), "parcels", output, "0", "--renamable", "#{dir}/renamable", "3"], &:read)
      assert_equal({ "status" => 3, "log" => ["tydy failed"] }, JSON.parse(out)["renamable"])
      _, status = Open3.capture2e("ruby", File.join(__dir__, "numbers.rb"), "parcels", output, "0", "--gem", "#{dir}/own")
      refute status.success?
    end
  end

  # The check with both switches on is counted as check_counts.rb counts
  # it, and the ledger is read; a check that wrote nothing has failed.
  def test_the_command_reads_the_full_check_and_the_ledger
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      place = { "path" => "app/models/crate.rb", "line" => 2, "column" => 0, "id" => "Ruby::NoMethod", "message" => "m" }
      File.write("#{dir}/full_check.json", JSON.generate("diagnostics" => [place.merge("finding_id" => "a"), place.merge("line" => 3, "folded_into" => "a")]))
      File.write("#{dir}/ledger.jsonl", "")
      document = JSON.parse(IO.popen(["ruby", File.join(__dir__, "numbers.rb"), "parcels", output, "0", "--full-check", "#{dir}/full_check.json", "0",
                                      "--ledger", "#{dir}/ledger.jsonl"], &:read))
      assert_equal({ "status" => 0, "places" => 2, "lines" => 1, "groups" => 1 }, document["full_check"])
      assert_equal [1, 2], document.dig("kpi", "check").values_at("lines", "places")
      assert_equal Kpi::NO_CHECKOUT, document.dig("kpi", "check", "reasons", "asks")
      assert_equal Kpi::NO_CHECKOUT, document.dig("kpi", "check", "reasons", "ungraded"), "the invented target has no checkout here"

      document = JSON.parse(IO.popen(["ruby", File.join(__dir__, "numbers.rb"), "parcels", output, "0", "--full-check", "#{dir}/none.json", "0"], &:read))
      assert_equal({ "status" => 1 }, document["full_check"])
      assert_equal Kpi::FULL_FAILED, document.dig("kpi", "check", "reasons", "lines")
    end
  end

  # A kept run must give the pipeline's numbers and the check's. The
  # document is printed either way, so the job keeps it, and the exit
  # status names what is missing.
  def test_the_command_fails_when_a_required_number_is_missing
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      File.write("#{dir}/full_check.json", JSON.generate("diagnostics" => []))
      command = ["ruby", File.join(__dir__, "numbers.rb"), "parcels", output]
      out, err, status = Open3.capture3(*command, "0", "--full-check", "#{dir}/full_check.json", "0", "--require-numbers")
      assert status.success?, err
      assert_equal 0, JSON.parse(out).dig("full_check", "status")

      out, err, status = Open3.capture3(*command, "0", "--require-numbers")
      refute status.success?
      assert_nil JSON.parse(out)["full_check"]
      assert_includes err, "parcels: the gem's check with both switches on did not run"

      out, err, status = Open3.capture3(*command, "0", "--full-check", "#{dir}/none.json", "0", "--require-numbers")
      refute status.success?
      assert_equal 1, JSON.parse(out).dig("full_check", "status")
      assert_includes err, "parcels: the gem's check with both switches on exited 1"

      File.write("#{dir}/run.log", "premise stopped: a body that is not on the list\nobserved: a note\nobserved: another note\nexit 1: the run\n")
      out, err, status = Open3.capture3(*command, "1", "--full-check", "#{dir}/full_check.json", "0", "--require-numbers")
      refute status.success?
      assert_equal 1, JSON.parse(out)["status"]
      assert_includes err, "parcels: run.sh exited 1: premise stopped: a body that is not on the list / exit 1: the run"
      refute_includes err, "observed", "a note stops nothing"
      refute_includes err, "both switches", "the gem's numbers stand apart from the pipeline's"
    end
  end

  # The check of the tests stands beside the app's, with how long it took.
  def test_the_command_reads_the_check_of_the_tests
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      place = { "path" => "test/crate_test.rb", "line" => 2, "column" => 0, "id" => "Ruby::NoMethod", "message" => "m", "finding_id" => "a" }
      File.write("#{dir}/tests.json", JSON.generate("seconds" => 41, "diagnostics" => [place]))
      document = JSON.parse(IO.popen(["ruby", File.join(__dir__, "numbers.rb"), "parcels", output, "0", "--full-check-tests", "#{dir}/tests.json", "0"], &:read))
      assert_equal({ "status" => 0, "places" => 1, "lines" => 1, "groups" => 1, "seconds" => 41 }, document["full_check_tests"])
      assert_equal [1, 1], document.dig("kpi", "check_tests").values_at("lines", "places")
      assert_nil document["full_check"]
    end
  end

  # How the run went is said beside the numbers, and two runs of one
  # commit, one with kept conformance results and one with none, are held
  # to the same numbers on everything else the pipeline gives.
  def test_the_steps_and_the_kept_conformances_are_said_apart_from_the_numbers
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      File.write("#{output}/stages.tsv", "prepare archives\t1.250\nconformance strong_parameters\t42.007\n")
      FileUtils.mkdir_p("#{output}/evidence")
      File.write("#{output}/evidence/strong_parameters_conformance.json", JSON.generate("loaded" => {}, "reused_from" => { "commit" => "b" * 40 }))
      File.write("#{output}/evidence/routes_conformance.json", JSON.generate("loaded" => {}))
      File.write("#{output}/evidence/questions.jsonl", "")
      kept = numbers(output)
      assert_equal [["prepare archives", 1.25], ["conformance strong_parameters", 42.007]], kept["stages"]
      assert_equal 1, kept["conformances_reused"]
  
      fresh = numbers(RunFolder.write("#{dir}/fresh", last: [FIRST], untyped: 12)).merge("started" => "2026-12-16T01:37:00Z")
      assert_equal [], fresh["stages"]
      assert_equal 0, fresh["conformances_reused"]
      assert_empty Numbers.same_pipeline(kept.merge("gem" => { "status" => 0 }), fresh)
  
      other = numbers(RunFolder.write("#{dir}/other", last: [FIRST, SECOND], untyped: 12))
      differences = Numbers.same_pipeline(kept, other)
      assert_equal %w[errors errors_by_id lines], differences.map { _1.split(":").first }
      File.write("#{dir}/kept.json", JSON.generate(kept))
      File.write("#{dir}/fresh.json", JSON.generate(fresh))
      File.write("#{dir}/other.json", JSON.generate(other))
      _, status = Open3.capture2e("ruby", File.join(__dir__, "numbers.rb"), "same", "#{dir}/kept.json", "#{dir}/fresh.json")
      assert status.success?
      printed, status = Open3.capture2e("ruby", File.join(__dir__, "numbers.rb"), "same", "#{dir}/kept.json", "#{dir}/other.json")
      refute status.success?
      assert_includes printed, "errors: 1 and 2"
    end
  end
  
  def test_the_folder_keeps_the_last_runs_and_lists_them_newest_first
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      (1..KeepRuns::KEPT + 2).each do |day|
        run = format("2026-12-%02dT0300Z-abcdef0", day)
        KeepRuns.keep("#{dir}/kept", run, [numbers(output), numbers(output, status: 1).merge("target" => "crates")])
      end
      runs = Dir.children("#{dir}/kept/runs").sort
      assert_equal KeepRuns::KEPT, runs.size
      assert_equal "2026-12-03T0300Z-abcdef0", runs.first
      index = JSON.parse(File.read("#{dir}/kept/index.json"))
      assert_equal "2026-12-22T0300Z-abcdef0", index.first["run"]
      assert_equal({ "status" => 0, "stage" => "with_candidates", "errors" => 1, "untyped_calls" => 12 },
        index.first["targets"]["parcels"].except("target_commit", "kpi"))
      assert_equal Kpi::VERSION, index.first["targets"]["parcels"]["kpi"]["version"], "the index carries each target's KPIs"
      readme = File.read("#{dir}/kept/README.md")
      assert_includes readme, "| Run | sigfactory | crates | parcels |"
      assert_includes readme, "| 2026-12-22T0300Z-abcdef0 | aaaaaaa | failed (exit 1) | 1 errors, 12 untyped |"
    end
  end

  # Each target's measure keeps its own document when it ends, so the
  # folder must end the same as when the run kept them all at once.
  def test_a_run_kept_one_target_at_a_time_is_the_run_kept_at_once
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      documents = [numbers(output), numbers(output, status: 1).merge("target" => "crates")]
      KeepRuns.keep("#{dir}/once", "2026-12-15T0300Z-abcdef0", documents)
      documents.reverse_each { KeepRuns.keep("#{dir}/apart", "2026-12-15T0300Z-abcdef0", [_1]) }
      files = ->(root) { Dir.glob("**/*", base: root).sort.to_h { [_1, File.file?("#{root}/#{_1}") && File.read("#{root}/#{_1}")] } }
      assert_equal files.("#{dir}/once"), files.("#{dir}/apart")
      assert_equal KeepRuns.row(documents.first), JSON.parse(File.read("#{dir}/apart/index.json")).first["targets"]["parcels"]
    end
  end

  # A run of a branch sits beside the main runs, names its ref, and leaves
  # the main runs, the index, and the table as they were.
  def test_a_branch_run_never_takes_the_place_of_a_main_run
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 12)
      KeepRuns.keep("#{dir}/kept", "2026-12-15T0300Z-abcdef0", [numbers(output)])
      before = %w[index.json README.md].to_h { [_1, File.read("#{dir}/kept/#{_1}")] }
      place = KeepRuns.keep_branch("#{dir}/kept", "claude/fix-crate", "2026-12-15T0300Z-abcdef0", [numbers(output)])
      assert_equal "#{dir}/kept/branches/claude-fix-crate/2026-12-15T0300Z-abcdef0", place
      assert_equal "claude/fix-crate", JSON.parse(File.read("#{place}/parcels.json"))["ref"]
      refute JSON.parse(File.read("#{dir}/kept/runs/2026-12-15T0300Z-abcdef0/parcels.json")).key?("ref")
      assert_equal before, %w[index.json README.md].to_h { [_1, File.read("#{dir}/kept/#{_1}")] }
      (1..KeepRuns::BRANCH_KEPT + 1).each do |hour|
        KeepRuns.keep_branch("#{dir}/kept", "claude/fix-crate", format("2026-12-16T%02d00Z-abcdef0", hour), [numbers(output)])
      end
      assert_equal KeepRuns::BRANCH_KEPT, Dir.children("#{dir}/kept/branches/claude-fix-crate").size
      assert_raises(ArgumentError) { KeepRuns.keep_branch("#{dir}/kept", "../main", "2026-12-15T0300Z-abcdef0", [numbers(output)]) }
    end
  end

  def test_a_run_name_that_does_not_sort_by_time_is_refused
    Dir.mktmpdir do |dir|
      assert_raises(ArgumentError) { KeepRuns.keep(dir, "latest", []) }
      assert_raises(ArgumentError) { KeepRuns.keep(dir, "2026-12-15T0300Z-abcdef0", [{ "target" => "../x" }]) }
    end
  end

  # kpi.jsonl outlives the kept runs: the runs kept before it existed seed
  # it, a main run adds one line, a branch run adds none, and the long list
  # of reasons stays in the run's document.
  def test_the_history_of_the_kpis_seeds_from_the_kept_runs_and_grows_by_main_runs
    Dir.mktmpdir do |dir|
      output = RunFolder.write("#{dir}/run", last: [FIRST], untyped: 7)
      old = numbers(output).except("kpi")
      KeepRuns.write("#{dir}/kept/runs", "2026-12-15T0300Z-abcdef0", [old])
      document = numbers(output).merge("kpi" => { "version" => 1, "refusals" => { "refused" => 2, "by_reason" => { "x" => 2 } } })
      KeepRuns.keep("#{dir}/kept", "2026-12-15T0400Z-abcdef1", [document])
      KeepRuns.keep("#{dir}/kept", "2026-12-15T0400Z-abcdef1", [document])
      KeepRuns.keep_branch("#{dir}/kept", "claude/fix-crate", "2026-12-15T0500Z-abcdef2", [document])
      lines = File.readlines("#{dir}/kept/kpi.jsonl").map { JSON.parse(_1) }

      assert_equal %w[2026-12-15T0300Z-abcdef0 2026-12-15T0400Z-abcdef1], lines.map { _1["run"] }
      seeded = lines.first.dig("targets", "parcels", "kpi")
      assert_equal 1, seeded["version"]
      assert_nil seeded.dig("hand_written", "signature_lines")
      assert_equal Kpi::NO_CHECKOUT, seeded.dig("hand_written", "reasons", "signature_lines")
      assert_equal({ "refused" => 2 }, lines.last.dig("targets", "parcels", "kpi", "refusals"))
      assert_equal 0, lines.last.dig("targets", "parcels", "status")
    end
  end
end

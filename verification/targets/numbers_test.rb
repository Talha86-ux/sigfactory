# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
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
        index.first["targets"]["parcels"].except("target_commit"))
      readme = File.read("#{dir}/kept/README.md")
      assert_includes readme, "| Run | sigfactory | crates | parcels |"
      assert_includes readme, "| 2026-12-22T0300Z-abcdef0 | aaaaaaa | failed (exit 1) | 1 errors, 12 untyped |"
    end
  end

  def test_a_run_name_that_does_not_sort_by_time_is_refused
    Dir.mktmpdir do |dir|
      assert_raises(ArgumentError) { KeepRuns.keep(dir, "latest", []) }
      assert_raises(ArgumentError) { KeepRuns.keep(dir, "2026-12-15T0300Z-abcdef0", [{ "target" => "../x" }]) }
    end
  end
end

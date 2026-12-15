# frozen_string_literal: true

require "minitest/autorun"
require_relative "wait_numbers"

class WaitNumbersTest < Minitest::Test
  RUN = "2026-12-15T0300Z-abcdef0"

  def commit(sha, message) = { "sha" => sha, "message" => message }

  def test_the_target_is_found_by_the_commit_that_names_its_run
    commits = [
      commit("c3", "Keep crates of #{RUN} (Actions run 7)"),
      commit("c2", "Keep parcels of #{RUN} (Actions run 8)"),
      commit("c1", "Keep parcels of #{RUN} (Actions run 7)\n\nbody")
    ]
    assert_equal({ "commit" => "c1", "path" => "runs/#{RUN}/parcels.json" }, WaitNumbers.find(commits, 7, "parcels"))
    assert_equal({ "commit" => "c3", "path" => "runs/#{RUN}/crates.json" }, WaitNumbers.find(commits, "7", "crates"))
    assert_nil WaitNumbers.find(commits, 7, "sacks")
  end

  def test_a_branch_run_is_found_under_its_ref
    commits = [commit("c1", "Keep crates,parcels of claude/fix-crate #{RUN} (Actions run 9)")]
    assert_equal "branches/claude-fix-crate/#{RUN}/parcels.json", WaitNumbers.find(commits, 9, "parcels")["path"]
  end

  # The commits before keep.sh named the run say nothing of it.
  def test_a_commit_that_names_no_run_is_passed_over
    commits = [commit("c1", "Keep the targets' numbers of #{RUN}"), commit("c0", "Keep parcels of #{RUN} (Actions run 70)")]
    assert_nil WaitNumbers.find(commits, 7, "parcels")
  end
end

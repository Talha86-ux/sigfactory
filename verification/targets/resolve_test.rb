# frozen_string_literal: true

# Runs the resolve step of targets.yml, the one that decides which commit a
# run measures and whether it is a main run, with a stand-in gh that
# answers from a table. A main run is the one row the index keeps, so a
# run of main's head must be one whatever named it, and a run of any other
# commit must keep its name.
require "minitest/autorun"
require "open3"
require "tmpdir"
require "yaml"

class ResolveTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  MAIN = "a" * 40
  OLD = "b" * 40

  def script
    file = File.join(ROOT, ".github/workflows/targets.yml")
    steps = YAML.safe_load_file(file).fetch("jobs").fetch("resolve").fetch("steps")
    steps.find { _1["id"] == "commit" }.fetch("run")
  end

  # The outputs the step writes, for the inputs a run is started with.
  def resolve(ref: "", branch: "", started_on: MAIN)
    Dir.mktmpdir do |dir|
      File.write("#{dir}/gh", <<~SH)
        #!/bin/bash
        case "$2" in
          */commits/main) echo #{MAIN} ;;
          */commits/#{MAIN}|*/commits/#{MAIN[0, 7]}) echo #{MAIN} ;;
          */commits/#{OLD}|*/commits/work/change) echo #{OLD} ;;
          *) exit 1 ;;
        esac
      SH
      File.chmod(0o755, "#{dir}/gh")
      env = {
        "PATH" => "#{dir}:#{ENV.fetch('PATH')}", "REF" => ref, "BRANCH" => branch,
        "GITHUB_SHA" => started_on, "GITHUB_REPOSITORY" => "owner/repo", "GITHUB_OUTPUT" => "#{dir}/out"
      }
      _out, err, status = Open3.capture3(env, "bash", "-e", "-c", script)
      assert status.success?, err
      File.readlines("#{dir}/out", chomp: true).to_h { _1.split("=", 2) }
    end
  end

  def test_a_run_of_mains_head_is_a_main_run
    assert_equal({ "sha" => MAIN, "ref" => "" }, resolve.slice("sha", "ref"))
    assert_equal({ "sha" => MAIN, "ref" => "" }, resolve(ref: MAIN).slice("sha", "ref"))
    assert_equal({ "sha" => MAIN, "ref" => "" }, resolve(ref: MAIN[0, 7]).slice("sha", "ref"))
  end

  def test_a_run_of_another_commit_keeps_its_name
    assert_equal({ "sha" => OLD, "ref" => OLD }, resolve(ref: OLD).slice("sha", "ref"))
    assert_equal({ "sha" => OLD, "ref" => "work/change" }, resolve(ref: "work/change").slice("sha", "ref"))
    assert_equal({ "sha" => OLD, "ref" => "work/change" }, resolve(branch: "work/change", started_on: OLD).slice("sha", "ref"))
  end

  def test_the_run_is_named_by_the_commit
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{4}Z-#{OLD[0, 7]}\z/, resolve(ref: OLD).fetch("run"))
  end
end

# frozen_string_literal: true

# keep.sh against a bare repository on disk: jobs that push at the same
# time each keep their target, and none loses another's.
require "minitest/autorun"
require "tmpdir"
require "json"
require "open3"
require_relative "numbers"
require_relative "run_folder"

class KeepTest < Minitest::Test
  KEEP = File.expand_path("keep.sh", __dir__)
  RUN = "2026-12-15T0300Z-abcdef0"

  def git(*args, chdir:)
    out, status = Open3.capture2e("git", *args, chdir:)
    assert status.success?, out
    out
  end

  def clone(origin, place)
    git("clone", "-q", origin, place, chdir: Dir.tmpdir)
    git("config", "user.name", "keeper", chdir: place)
    git("config", "user.email", "keeper@example.com", chdir: place)
    place
  end

  def test_jobs_that_push_together_keep_every_target
    Dir.mktmpdir do |dir|
      origin = "#{dir}/origin.git"
      git("init", "-q", "--bare", "-b", "main", origin, chdir: dir)
      seed = clone(origin, "#{dir}/seed")
      git("commit", "-q", "--allow-empty", "-m", "start", chdir: seed)
      git("push", "-q", "origin", "HEAD:main", "HEAD:targets", chdir: seed)
      output = RunFolder.write("#{dir}/run", last: [], untyped: 3)
      targets = %w[crates parcels sacks]
      jobs = targets.map do |target|
        file = "#{dir}/#{target}.json"
        document = Numbers.of(target:, output:, status: 0, sigfactory: "a" * 40, started: "2026-12-15T03:00:00Z")
        File.write(file, JSON.generate(document))
        place = clone(origin, "#{dir}/job-#{target}")
        env = { "KEPT_FOLDER" => "#{dir}/kept-#{target}", "GITHUB_RUN_ID" => "42" }
        Thread.new { Open3.capture2e(env, "bash", KEEP, RUN, "", file, chdir: place) }
      end
      jobs.map(&:value).each { |out, status| assert status.success?, out }
      check = clone(origin, "#{dir}/check")
      git("checkout", "-q", "targets", chdir: check)
      assert_equal targets, JSON.parse(File.read("#{check}/index.json")).first["targets"].keys.sort
      log = git("log", "--format=%s", "targets", chdir: check).lines.map(&:chomp)
      assert_equal targets.map { "Keep #{_1} of #{RUN} (Actions run 42)" }.sort, log.grep(/\AKeep /).sort
    end
  end
end

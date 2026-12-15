# frozen_string_literal: true

# Waits until one target of one Targets run has its numbers on the targets
# branch, and prints them, so a ticket stops waiting when its own target is
# done and not when the slowest one is:
#   ruby verification/targets/wait_numbers.rb <actions run id> <target> [--every SECONDS]
# It prints the place of the document, then the target's row of the index
# (KeepRuns.row) as JSON. It exits 0 once the numbers are kept, and 1 when
# the run ends without them. It reads GitHub through `gh`, so it needs no
# checkout of the targets branch.
#
# Each measure keeps its target with a commit that names the Actions run
# (keep.sh), so the commit is how the run is found: the name of the run's
# folder is fixed in the run, and nothing outside it can work it out.

require "json"
require "open3"
require_relative "keep_runs"

module WaitNumbers
  KEPT = /\AKeep (?<targets>[\w,-]+) of (?:(?<ref>\S+) )?(?<run>\S+) \(Actions run (?<id>\d+)\)\z/

  # The commit and the path of the target's document, from the targets
  # branch's commits, newest first, or nil while it is not there.
  def self.find(commits, run_id, target)
    commits.each do |commit|
      found = commit.fetch("message").lines.first.to_s.chomp.match(KEPT) or next
      next unless found[:id] == run_id.to_s && found[:targets].split(",").include?(target)

      folder = found[:ref] ? "branches/#{KeepRuns.slug(found[:ref])}" : "runs"
      return { "commit" => commit.fetch("sha"), "path" => "#{folder}/#{found[:run]}/#{target}.json" }
    end
    nil
  end

  def self.gh(*args)
    out, status = Open3.capture2("gh", "api", *args)
    raise "gh api #{args.first} failed" unless status.success?

    out
  end

  def self.commits
    JSON.parse(gh("repos/{owner}/{repo}/commits?sha=targets&per_page=100")).map { { "sha" => _1["sha"], "message" => _1.dig("commit", "message") } }
  end

  def self.wait(run_id, target, every)
    loop do
      # The run's state first, so a run that ends just after the look at
      # the branch is looked at once more.
      done = gh("repos/{owner}/{repo}/actions/runs/#{run_id}", "--jq", ".status").strip == "completed"
      if (kept = find(commits, run_id, target))
        document = JSON.parse(gh("repos/{owner}/{repo}/contents/#{kept['path']}?ref=#{kept['commit']}", "-H", "Accept: application/vnd.github.raw"))
        puts kept["path"]
        puts JSON.pretty_generate(KeepRuns.row(document))
        return 0
      end
      if done
        warn "run #{run_id} ended and kept no numbers of #{target}"
        return 1
      end
      sleep every
    end
  end
end

if $PROGRAM_NAME == __FILE__
  every = (Integer(ARGV.slice!(ARGV.index("--every"), 2).last) if ARGV.include?("--every")) || 30
  run_id, target = ARGV
  abort "usage: wait_numbers.rb <actions run id> <target> [--every SECONDS]" unless run_id&.match?(/\A\d+\z/) && target
  exit WaitNumbers.wait(run_id, target, every)
end

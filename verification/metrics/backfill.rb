# frozen_string_literal: true

# Writes a history line for each past commit that changed verification/, from
# the files of that commit alone. Only the Lean counts can be read this way:
# the target and type counts need a run, so these lines leave them null.
#
#   ruby verification/metrics/backfill.rb [REF] > lines.jsonl
require "tmpdir"
require_relative "measure"

ref = ARGV.fetch(0, "origin/main")
commits = IO.popen(["git", "log", "--reverse", "--format=%H %cI", ref, "--", "verification"], &:readlines)
commits.each do |entry|
  sha, time = entry.split
  Dir.mktmpdir do |dir|
    system("git archive #{sha} verification | tar -x -C #{dir}", exception: true)
    line = Metrics.line(target_name: nil, target_dir: nil, commit: sha, at: Time.iso8601(time).utc,
      root: File.join(dir, "verification"))
    puts JSON.generate(line)
  end
end

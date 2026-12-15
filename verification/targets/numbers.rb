# frozen_string_literal: true

# The numbers of one run of run.sh on one target, as one JSON document:
#   ruby verification/targets/numbers.rb <target> <output folder> <exit status> [--started TIME]
# The scheduled job (.github/workflows/targets.yml) writes one per target
# and keeps them, so a ticket names two runs and compares them instead of
# running the target again. It reads the last stage of the output folder
# as compare.rb does, so the numbers mean what that comparison means: the
# errors, by id and each one with its place, and the untyped calls.
#
# A run that failed has no numbers. The document still says which commits
# it ran, with its exit status and the last lines of its log, so a missing
# number is never read as zero.

require "json"
require_relative "last_stage"

module Numbers
  # How many lines of a failed run's log the document keeps.
  LOG_LINES = 20

  # target: the folder name under verification/targets.
  # status: run.sh's exit status.
  def self.of(target:, output:, status:, sigfactory:, started: nil)
    document = { "target" => target, "sigfactory" => sigfactory, "target_commit" => target_commit(target),
                 "started" => started, "status" => status }
    return document.merge("log" => log_tail(output)) unless status.zero?

    stage = LastStage.read(output)
    errors = stage.errors.sort_by(&:order)
    document.merge(
      "stage" => stage.name,
      "errors" => errors.size,
      "errors_by_id" => errors.map(&:id).tally.sort.to_h,
      "untyped_calls" => stage.untyped,
      "lines" => errors.map { { "path" => _1.path, "line" => _1.line, "column" => _1.column, "id" => _1.id, "message" => _1.message } }
    )
  end

  # The commit the repository pins the target at, which run.sh runs. It
  # is read from the tree, not from the submodule: the submodule may not
  # be checked out, and git would then answer with this repository's own.
  def self.target_commit(target)
    out = IO.popen(["git", "-C", __dir__, "ls-tree", "HEAD", target], err: File::NULL, &:read)
    out[/\A160000 commit (\h{40})\t/, 1]
  end

  def self.log_tail(output)
    log = "#{output}.log"
    File.exist?(log) ? File.readlines(log, chomp: true).last(LOG_LINES) : []
  end
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  at = args.index("--started")
  started = at && args.slice!(at, 2).last
  abort "usage: numbers.rb <target> <output folder> <exit status> [--started TIME]" unless args.size == 3 && args[2].match?(/\A\d+\z/)
  target, output, status = args
  sigfactory = IO.popen(["git", "-C", __dir__, "rev-parse", "HEAD"], &:read).strip
  puts JSON.pretty_generate(Numbers.of(target:, output:, status: Integer(status), sigfactory:, started:))
end

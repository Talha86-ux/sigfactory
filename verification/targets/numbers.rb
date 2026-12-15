# frozen_string_literal: true

# The numbers of one run of run.sh on one target, as one JSON document:
#   ruby verification/targets/numbers.rb <target> <output folder> <exit status> [--started TIME]
#     [--gem FOLDER STATUS] [--renamable FOLDER STATUS]
# The scheduled job (.github/workflows/targets.yml) writes one per target
# and keeps them, so a ticket names two runs and compares them instead of
# running the target again. It reads the last stage of the output folder
# as compare.rb does, so the numbers mean what that comparison means: the
# errors, by id and each one with its place, and the untyped calls.
#
# With --gem, it also reads the output folder of own_results.rb on a copy
# that gem_app.sh made: what the gem itself says on the target, before the
# checker's own result types are written (`sigfactory check --no-baseline`,
# each line, and the untyped calls), and what writing them would change.
# A gem run that failed is said the same way, with its status.
#
# With --renamable, it also reads the output folder of renamable.rb on the
# run: how many of the app's methods tydy can rename with the signatures
# of the run, and why it refuses the others.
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
  def self.of(target:, output:, status:, sigfactory:, started: nil, gem: nil, renamable: nil)
    document = { "target" => target, "sigfactory" => sigfactory, "target_commit" => target_commit(target),
                 "started" => started, "status" => status }
    document["gem"] = gem_numbers(**gem) if gem
    document["renamable"] = renamable_numbers(**renamable) if renamable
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

  # folder: own_results.rb's output; status: its exit status.
  def self.gem_numbers(folder:, status:)
    summary = File.join(folder, "summary.json")
    return { "status" => status, "log" => log_tail(folder) } unless status.zero? && File.exist?(summary)

    lines = File.readlines(File.join(folder, "check-before.jsonl"), chomp: true).filter_map { JSON.parse(_1) rescue nil }
    own = JSON.parse(File.read(summary))
    { "status" => 0,
      "check_lines" => lines.size,
      "check_lines_by_id" => lines.map { _1["id"] }.tally.sort.to_h,
      "untyped_calls" => own.fetch("untyped_calls").first,
      "untyped_roots" => own.fetch("untyped_roots"),
      "lines" => lines.map { _1.slice("path", "line", "column", "severity", "id", "message") },
      "own_results" => { "methods" => own.fetch("defs_in_checked_files"), "methods_typed" => own.fetch("methods_typed"),
                         "ivars" => own.fetch("ivars"), "ivars_typed" => own.fetch("ivars_typed"),
                         "untyped_calls" => own.fetch("untyped_calls").last, "check_lines" => own.fetch("check_lines").last } }
  end

  # folder: renamable.rb's output; status: its exit status.
  def self.renamable_numbers(folder:, status:)
    summary = File.join(folder, "summary.json")
    return { "status" => status, "log" => log_tail(folder) } unless status.zero? && File.exist?(summary)

    { "status" => 0 }.merge(JSON.parse(File.read(summary)))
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
  usage = "usage: numbers.rb <target> <output folder> <exit status> [--started TIME] [--gem FOLDER STATUS] [--renamable FOLDER STATUS]"
  gem, renamable = %w[--gem --renamable].map do |option|
    at = args.index(option)
    next unless at

    folder, status = args.slice!(at, 3).drop(1)
    abort usage unless status.to_s.match?(/\A\d+\z/)
    { folder:, status: Integer(status) }
  end
  abort usage unless args.size == 3 && args[2].match?(/\A\d+\z/)
  target, output, status = args
  sigfactory = IO.popen(["git", "-C", __dir__, "rev-parse", "HEAD"], &:read).strip
  puts JSON.pretty_generate(Numbers.of(target:, output:, status: Integer(status), sigfactory:, started:, gem:, renamable:))
end

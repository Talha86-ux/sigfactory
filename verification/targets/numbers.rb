# frozen_string_literal: true

# The numbers of one run of run.sh on one target, as one JSON document:
#   ruby verification/targets/numbers.rb <target> <output folder> <exit status> [--started TIME]
#     [--gem FOLDER STATUS] [--renamable FOLDER STATUS] [--full-check FILE STATUS] [--full-check-tests FILE STATUS] [--ledger FILE]
#     [--require-numbers]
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
# Each run also says how long each step took (stages.tsv, which run.sh
# writes) and how many conformances gave back a kept result in place of
# running (conformance_cache.rb). Neither is a number of the app: two
# runs of one commit, one with kept results and one with none, agree on
# every other number the pipeline gives (Numbers.same_pipeline).
#
# With --full-check, it also reads full_check.rb's output: the target
# checked with both types_from_bodies and check_templates on. With
# --ledger, the ledger of graded check lines (ledger.rb) gives each place
# of that check its verdict, or none when no one graded it yet. Both
# checks count requests for a type under asks, separately from errors. With
# --full-check-tests, it reads full_check.rb --tests: the places in test/
# and spec/ with check_tests on too, which the tests' own KPI counts apart
# from the app's.
#
# The document ends with the run's KPIs (kpi.rb, docs/metrics.md), which
# the dashboard reads: each one, or null with the reason it is missing.
#
# A run that failed has no numbers. The document still says which commits
# it ran, with its exit status and the last lines of its log, so a missing
# number is never read as zero.
#
# With --require-numbers, it still prints the document, and then exits 1
# with the reasons when the pipeline or the check with both switches gave
# no numbers. A scheduled job that ends green while a target's check KPI is
# empty hides the gap: one target's stayed empty for hours when a
# failed pipeline dropped the gem's numbers too, and nothing turned red.

require "json"
require_relative "last_stage"
require_relative "kpi"
require_relative "ledger"
require_relative "check_counts"

module Numbers
  # How many lines of a failed run's log the document keeps.
  LOG_LINES = 20
  # What run.sh's pipeline gives, as against how it ran (stages, reused)
  # and what later steps of the job add (gem, renamable).
  PIPELINE = %w[target sigfactory target_commit status stage errors errors_by_id untyped_calls lines].freeze

  # The checkout of sigfactory the run measured.
  ROOT = File.expand_path("../..", __dir__)

  # target: the folder name under verification/targets.
  # status: run.sh's exit status.
  # trust: the KPIs of the checkout itself (Kpi.trust), the same for every
  # target; read from ROOT when not given.
  # full_check: full_check.rb's file and exit status.
  # full_check_tests: the same of full_check.rb --tests.
  # ledger: the file of the ledger of graded check lines.
  def self.of(target:, output:, status:, sigfactory:, started: nil, gem: nil, renamable: nil, full_check: nil, ledger: nil,
              full_check_tests: nil, trust: nil, finished: Time.now.utc)
    document = measured(target:, output:, status:, sigfactory:, started:, gem:, renamable:)
    diagnostics = full_diagnostics(full_check)
    document["full_check"] = full_numbers(full_check.fetch(:status), diagnostics) if full_check
    tests = full_diagnostics(full_check_tests)
    document["full_check_tests"] = full_numbers(full_check_tests.fetch(:status), tests).merge(seconds(full_check_tests)) if full_check_tests
    if full_check_tests && renamable && !document["renamable_tests"]
      document["renamable_tests"] = { "status" => 1, "log" => ["Missing test rename status"] }
    end
    document.merge("kpi" => Kpi.of(document, renamable: renamable&.fetch(:folder), target_dir: File.join(__dir__, target),
                                             trust: trust || (@trust ||= Kpi.trust(ROOT)), finished:,
                                             full_check: diagnostics, full_check_tests: tests, ledger: ledger && Ledger.read(ledger)))
  end

  # Why a document lacks the numbers a kept run must have: the pipeline's
  # and the check's with both switches on. Empty when it has both.
  def self.missing(document)
    reasons = []
    reasons << "run.sh exited #{document["status"]}: #{stops(Array(document["log"])).join(" / ")}" unless document["status"].zero?
    full = document["full_check"]
    if full.nil?
      reasons << "the gem's check with both switches on did not run (see the gem's status and log in the document)"
    elsif !full["status"].zero?
      reasons << "the gem's check with both switches on exited #{full["status"]}"
    end
    (CheckCounts.incomplete(document) - ["full_check"]).each do |stage|
      reasons << "#{stage} has no complete result"
    end
    reasons
  end

  # The lines that say why the pipeline stopped, and its last line. A run
  # prints its notes after its stops, so the last lines alone named notes
  # that stop nothing and sent a reader to the wrong methods.
  def self.stops(log)
    stopped = log.grep(/stopped/).first(3)
    (stopped + log.last(stopped.empty? ? 3 : 1)).uniq
  end

  # How long the check took, when full_check.rb wrote it.
  def self.seconds(full_check)
    file = full_check.fetch(:file)
    found = File.file?(file) ? JSON.parse(File.read(file))["seconds"] : nil
    found ? { "seconds" => found } : {}
  end

  def self.full_diagnostics(full_check)
    return nil unless full_check && full_check.fetch(:status).zero? && File.file?(full_check.fetch(:file))

    rows = JSON.parse(File.read(full_check.fetch(:file))).fetch("diagnostics")
    rows unless CheckCounts.stopped?(rows)
  end

  # A check that wrote no file counts as failed, so no count is read as zero.
  def self.full_numbers(status, diagnostics)
    return { "status" => status.zero? ? 1 : status } unless diagnostics

    { "status" => 0 }.merge(CheckCounts.count(diagnostics))
  end

  def self.measured(target:, output:, status:, sigfactory:, started:, gem:, renamable:)
    document = { "target" => target, "sigfactory" => sigfactory, "target_commit" => target_commit(target),
                 "started" => started, "status" => status,
                 "stages" => stages(output), "conformances_reused" => reused(output) }
    document["gem"] = gem_numbers(**gem) if gem
    document["renamable"] = renamable_numbers(**renamable) if renamable
    if renamable
      folder = File.join(renamable.fetch(:folder), "tests")
      result = File.join(folder, "status")
      document["renamable_tests"] = renamable_numbers(folder:, status: Integer(File.read(result))) if File.file?(result)
    end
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
      .merge(gamma(folder)).merge(slots(folder))
  end

  # gamma_split.rb's counts, which the job writes under own_results.rb's
  # folder: the methods the gem types, split by whether they stand on a
  # hypothesis of a shipped contract. Nothing when the step did not write
  # them, so the KPI says why.
  def self.gamma(folder)
    split = File.join(folder, "gamma", "split.json")
    return {} unless File.file?(split)

    found = JSON.parse(File.read(split))
    { "gamma" => found.slice("measure", "hypotheses", "methods_typed", "unconditional", "conditional")
                      .merge("typed_only_withdrawn" => found.fetch("typed_only_withdrawn").size) }
  end

  # The count of the typed slots, which the job writes under own_results.rb's
  # folder as slots/slots.json. Nothing when the step did not write it, so
  # the KPI says why.
  def self.slots(folder)
    found = File.join(folder, "slots", "slots.json")
    File.file?(found) ? { "slots" => JSON.parse(File.read(found)) } : {}
  end

  # folder: renamable.rb's output; status: its exit status. The seconds
  # its tydy step took are kept too, since that step was once most of a run.
  def self.renamable_numbers(folder:, status:)
    summary = File.join(folder, "summary.json")
    return { "status" => status, "log" => log_tail(folder) } unless status.zero?
    return { "status" => 1, "log" => ["Missing rename summary"] } unless File.file?(summary)

    counts = JSON.parse(File.read(summary))
    asked = counts["asked"]
    verdicts = File.join(folder, "verdicts.jsonl")
    unless complete_verdicts?(verdicts, asked)
      return { "status" => 1, "log" => ["Missing rename verdicts"] }
    end

    time = File.join(folder, "time.txt")
    seconds = File.exist?(time) ? File.read(time)[/ in (\d+) seconds/, 1]&.to_i : nil
    { "status" => 0 }.merge(counts).merge({ "seconds" => seconds }.compact)
  end

  # A second answer for one method cannot stand in for a missing one.
  def self.complete_verdicts?(file, asked)
    return false unless asked.is_a?(Integer) && asked >= 0
    return asked.zero? unless File.file?(file)

    seen = {}
    File.foreach(file) do |line|
      row = JSON.parse(line)
      return false unless row.is_a?(Array) && row.first.is_a?(String) && [true, false].include?(row[1])
      return false if seen[row.first]

      seen[row.first] = true
    end
    seen.size == asked
  rescue JSON::ParserError
    false
  end

  # The commit the repository pins the target at, which run.sh runs. It
  # is read from the tree, not from the submodule: the submodule may not
  # be checked out, and git would then answer with this repository's own.
  def self.target_commit(target)
    out = IO.popen(["git", "-C", __dir__, "ls-tree", "HEAD", target], err: File::NULL, &:read)
    out[/\A160000 commit (\h{40})\t/, 1]
  end

  # Each step's name and seconds, in the order they ran.
  def self.stages(output)
    file = File.join(output, "stages.tsv")
    return [] unless File.file?(file)

    File.readlines(file, chomp: true).map do |line|
      name, seconds = line.split("\t")
      [name, Float(seconds)]
    end
  end

  # How many conformances printed a kept result (its evidence says where
  # from) in place of running.
  def self.reused(output)
    Dir[File.join(output, "evidence", "*.json")].count do |file|
      JSON.parse(File.read(file)).then { _1.is_a?(Hash) && _1.key?("reused_from") }
    end
  end

  # The differences between two documents in what the pipeline gives,
  # as lines; none when they agree.
  def self.same_pipeline(one, other)
    PIPELINE.filter_map do |key|
      next if one[key] == other[key]

      "#{key}: #{JSON.generate(one[key])[0, 200]} and #{JSON.generate(other[key])[0, 200]}"
    end
  end

  def self.log_tail(output)
    log = "#{output}.log"
    File.exist?(log) ? File.readlines(log, chomp: true).last(LOG_LINES) : []
  end
end

if $PROGRAM_NAME == __FILE__ && ARGV.first == "same"
  # numbers.rb same <document> <document>: exits 1 and names each
  # difference when the two runs' pipelines disagree.
  abort "usage: numbers.rb same <document> <document>" unless ARGV.size == 3
  one, other = ARGV.drop(1).map { JSON.parse(File.read(_1)) }
  differences = Numbers.same_pipeline(one, other)
  differences.each { warn _1 }
  exit(differences.empty? ? 0 : 1)
elsif $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  at = args.index("--started")
  started = at && args.slice!(at, 2).last
  at = args.index("--ledger")
  ledger = at && args.slice!(at, 2).last
  required = !args.delete("--require-numbers").nil?
  usage = "usage: numbers.rb <target> <output folder> <exit status> [--started TIME] [--gem FOLDER STATUS] [--renamable FOLDER STATUS]" \
          " [--full-check FILE STATUS] [--full-check-tests FILE STATUS] [--ledger FILE] [--require-numbers] | numbers.rb same <document> <document>"
  gem, renamable, full_check, full_check_tests = %w[--gem --renamable --full-check --full-check-tests].map do |option|
    at = args.index(option)
    next unless at

    place, status = args.slice!(at, 3).drop(1)
    abort usage unless status.to_s.match?(/\A\d+\z/)
    { (option.start_with?("--full-check") ? :file : :folder) => place, status: Integer(status) }
  end
  abort usage unless args.size == 3 && args[2].match?(/\A\d+\z/)
  target, output, status = args
  sigfactory = IO.popen(["git", "-C", __dir__, "rev-parse", "HEAD"], &:read).strip
  document = Numbers.of(target:, output:, status: Integer(status), sigfactory:, started:, gem:, renamable:, full_check:, full_check_tests:, ledger:)
  puts JSON.pretty_generate(document)
  missing = required ? Numbers.missing(document) : []
  missing.each { warn "#{target}: #{_1}" }
  exit 1 unless missing.empty?
end

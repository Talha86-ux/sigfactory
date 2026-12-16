# frozen_string_literal: true

# Keeps the documents of one scheduled run of the targets in a folder that
# holds the last runs, the checkout of the targets branch:
#   ruby verification/targets/keep_runs.rb <folder> <run> [--ref REF] <numbers.json ...>
# The run is a name that sorts by time, such as 2026-12-15T1337Z-6511ab9.
# Each run is a folder runs/<run>/ with one document per target, as
# numbers.rb writes it. The workflow keeps a run one target at a time, as
# each target's measure ends, so each call adds its documents to the ones
# the run's folder holds and lists them all. Only the last KEPT runs stay, so the branch does
# not grow. index.json lists them, newest first, and README.md is the same
# list as a table that GitHub shows on the branch's page, so a reader sees
# which runs to compare without fetching anything.
#
#
# With --ref, the run is one of a branch or a commit other than main's,
# dispatched by hand to see what a change does before it lands. It goes to
# branches/<ref>/<run>/, and each document names the ref. It never touches
# runs/, index.json, or README.md, so it cannot take the place of a main
# row. Each ref keeps its last BRANCH_KEPT runs, and only the BRANCHES refs
# with the newest runs stay.
#
# A main run also adds one line to kpi.jsonl, which is never trimmed, so
# the dashboard (verification/metrics/dashboard.rb) draws more than the
# kept runs: the run, the sigfactory commit, and for each target its
# status and the KPIs of docs/metrics.md without the long list of refusal
# reasons, which stays in the run's documents. When the file is missing,
# the kept runs seed it, with the KPIs kpi.rb gives from a document alone.
#
# It writes only into the folder and never commits: the workflow does.

require "json"
require "fileutils"
require "time"
require_relative "kpi"

module KeepRuns
  KEPT = 20
  RUN = /\A\d{4}-\d{2}-\d{2}T\d{4}Z-\h{7,40}\z/
  BRANCH_KEPT = 5
  BRANCHES = 20
  HISTORY = "kpi.jsonl"
  # The KPIs a history line leaves out: they stay in the run's documents.
  LONG = %w[by_reason].freeze

  def self.keep(folder, run, documents)
    write(File.join(folder, "runs"), run, documents)
    remember(folder, run, documents)
    runs = Dir.children(File.join(folder, "runs")).select { _1.match?(RUN) }.sort.reverse
    runs.drop(KEPT).each { FileUtils.rm_r(File.join(folder, "runs", _1)) }
    index = runs.first(KEPT).map { summary(folder, _1) }
    File.write(File.join(folder, "index.json"), "#{JSON.pretty_generate(index)}\n")
    File.write(File.join(folder, "README.md"), table(index))
    index
  end

# Adds the run to kpi.jsonl, first seeding the file from the kept runs
# before this one when it is missing. Each target's measure keeps its
# document alone, so the run's line is written again from every document
# the run's folder holds, in the place the run's first target gave it.
def self.remember(folder, run, _documents)
  path = File.join(folder, HISTORY)
  unless File.exist?(path)
    older = Dir.children(File.join(folder, "runs")).select { _1.match?(RUN) && _1 < run }.sort
    lines = older.map { line(_1, kept(folder, _1)) }
    File.write(path, lines.map { "#{JSON.generate(_1)}\n" }.join)
  end
  now = "#{JSON.generate(line(run, kept(folder, run)))}\n"
  lines = File.readlines(path)
  at = lines.index { JSON.parse(_1)["run"] == run }
  at ? lines[at] = now : lines << now
  File.write(path, lines.join)
end

def self.kept(folder, run) = Dir[File.join(folder, "runs", run, "*.json")].sort.map { JSON.parse(File.read(_1)) }

# One line of kpi.jsonl. A document numbers.rb wrote before it wrote
# `kpi` gets the KPIs kpi.rb can give from the document alone.
def self.line(run, documents)
  targets = documents.sort_by { _1.fetch("target") }.to_h do |document|
    kpi = document["kpi"] || Kpi.of(document, renamable: nil, target_dir: nil, trust: nil, finished: ran_at(run))
    [document.fetch("target"), { "status" => document["status"], "kpi" => short(kpi) }]
  end
  { "run" => run, "sigfactory" => documents.first&.fetch("sigfactory", nil), "targets" => targets }
end

def self.short(kpi)
  kpi.transform_values do |group|
    next group unless group.is_a?(Hash)

    group.reject { LONG.include?(_1) }.then { |kept| kept["reasons"] ? kept.merge("reasons" => kept["reasons"].reject { |key, _| LONG.include?(key) }) : kept }
  end
end

# The time in a run's name, when the keep job named it.
def self.ran_at(run) = Time.strptime(run[0, 16], "%Y-%m-%dT%H%M%z")

  # Returns the folder of the run, branches/<ref>/<run>.
  def self.keep_branch(folder, ref, run, documents)
    raise ArgumentError, "a ref is a branch name or a commit, not #{ref.inspect}" unless ref.match?(%r{\A[\w./-]+\z}) && !ref.include?("..")

    branches = File.join(folder, "branches")
    place = File.join(branches, slug(ref))
    write(place, run, documents.map { _1.merge("ref" => ref) })
    Dir.children(place).select { _1.match?(RUN) }.sort.reverse.drop(BRANCH_KEPT).each { FileUtils.rm_r(File.join(place, _1)) }
    newest = Dir.children(branches).to_h { [_1, Dir.children(File.join(branches, _1)).select { |run| run.match?(RUN) }.max.to_s] }
    newest.keys.sort_by { newest[_1] }.reverse.drop(BRANCHES).each { FileUtils.rm_r(File.join(branches, _1)) }
    File.join(place, run)
  end

  # A ref as one folder name: claude/fix-x is claude-fix-x.
  def self.slug(ref) = ref.tr("/", "-")

  def self.write(parent, run, documents)
    raise ArgumentError, "a run is named like 2026-12-15T1337Z-6511ab9, not #{run}" unless run.match?(RUN)

    place = File.join(parent, run)
    FileUtils.mkdir_p(place)
    documents.each do |document|
      target = document.fetch("target")
      raise ArgumentError, "no target is named #{target}" unless target.match?(/\A[a-z0-9_-]+\z/)

      File.write(File.join(place, "#{target}.json"), "#{JSON.pretty_generate(document)}\n")
    end
  end

  # One run in the index: what each target's document says, without the
  # lines.
  def self.summary(folder, run)
    targets = Dir[File.join(folder, "runs", run, "*.json")].sort.to_h do |path|
      document = JSON.parse(File.read(path))
      [document.fetch("target"), row(document)]
    end
    sigfactory = targets.empty? ? nil : JSON.parse(File.read(Dir[File.join(folder, "runs", run, "*.json")].min)).fetch("sigfactory")
    { "run" => run, "sigfactory" => sigfactory, "targets" => targets }
  end

  # One target's cell of the index, which wait_numbers.rb prints too.
  def self.row(document)
    row = document.slice("target_commit", "status", "stage", "errors", "untyped_calls")
    gem = document["gem"]
    row["gem"] = gem.slice("status", "check_lines", "untyped_calls", "own_results") if gem
    row["renamable"] = document["renamable"].slice("status", "asked", "renamable", "renamable_with_other_assumptions", "fixed_names", "free_renamable", "template_lines") if document["renamable"]
    if (tests = document["renamable_tests"])
      row["renamable_tests"] = tests.slice("status", "asked", "fixed_names", "free_renamable")
    end
    if (views = document.dig("comparison", "templates"))
      row["templates"] = views.slice("asked", "renamable", "renamable_with_other_assumptions", "template_lines", "checked_templates", "compiled_templates")
    end
    row["kpi"] = document["kpi"] if document["kpi"]
    row
  end

  def self.table(index)
    targets = index.flat_map { _1.fetch("targets").keys }.uniq.sort
    lines = ["# The numbers of the targets", "",
             "The last #{KEPT} scheduled runs of `verification/targets/run.sh`, newest first.",
             "Each cell is the errors of the last stage and the untyped calls, then what the gem itself says on the target: its check lines and untyped calls, and the methods and instance variables of the app whose types it would write; then the methods tydy can rename.",
             "Rows with a free-name share use the gem in a clone. Tydy searches checked files, Ruby files and templates listed by Git, including untracked files that Git does not ignore.",
             "The first share includes every method asked about. The second excludes names fixed by a route or another external use. Earlier rows searched only the portable check folder.",
             "`runs/<run>/<target>.json` lists each error and each check line.", "",
             "| Run | sigfactory | #{targets.join(' | ')} |",
             "| --- | --- |#{' --- |' * targets.size}"]
    index.each do |row|
      cells = targets.map { cell(row.fetch("targets")[_1]) }
      lines << "| #{row.fetch('run')} | #{row.fetch('sigfactory').to_s[0, 7]} | #{cells.join(' | ')} |"
    end
    "#{lines.join("\n")}\n"
  end

  def self.cell(numbers)
    return "" unless numbers
    return "failed (exit #{numbers.fetch('status')})" unless numbers.fetch("status").zero?

    pipeline = "#{numbers.fetch('errors')} errors, #{numbers.fetch('untyped_calls') || '?'} untyped"
    gem = numbers["gem"]
    cell = gem ? "#{pipeline}; gem #{gem_cell(gem)}" : pipeline
    renamable = numbers["renamable"]
    return cell unless renamable
    return "#{cell}; renamable failed (exit #{renamable.fetch('status')})" unless renamable.fetch("status").zero?

    total = renamable.fetch("renamable") + renamable.fetch("renamable_with_other_assumptions")
    asked = renamable.fetch("asked")
    cell = "#{cell}; renamable #{total}/#{asked}"
    return cell unless renamable.key?("fixed_names")

    cell = "#{cell}; free names #{renamable.fetch('free_renamable')}/#{asked - renamable.fetch('fixed_names')}; template refusals #{renamable.fetch('template_lines')}"
    if (tests = numbers["renamable_tests"])
      if tests.fetch("status").zero?
        cell += "; free with tests #{tests.fetch('free_renamable')}/#{tests.fetch('asked') - tests.fetch('fixed_names')}"
      else
        cell += "; rename with tests failed (exit #{tests.fetch('status')})"
      end
    end
    views = numbers["templates"] or return cell

    renamed = views.fetch("renamable") + views.fetch("renamable_with_other_assumptions")
    "#{cell}; with templates #{renamed}/#{views.fetch('asked')}, template refusals #{views.fetch('template_lines')}, checked #{views.fetch('checked_templates')}/#{views.fetch('compiled_templates')}"
  end

  def self.gem_cell(gem)
    return "failed (exit #{gem.fetch('status')})" unless gem.fetch("status").zero?

    own = gem.fetch("own_results")
    "#{gem.fetch('check_lines')} lines, #{gem.fetch('untyped_calls')} untyped, " \
      "methods #{own.fetch('methods_typed')}/#{own.fetch('methods')}, ivars #{own.fetch('ivars_typed')}/#{own.fetch('ivars')}"
  end
end

if $PROGRAM_NAME == __FILE__
  folder, run, *files = ARGV
  ref = (files.shift(2).last if files.first == "--ref")
  abort "usage: keep_runs.rb <folder> <run> [--ref REF] <numbers.json ...>" unless folder && run && !files.empty?
  documents = files.map { JSON.parse(File.read(_1)) }
  if ref
    puts KeepRuns.keep_branch(folder, ref, run, documents)
  else
    KeepRuns.keep(folder, run, documents)
  end
end

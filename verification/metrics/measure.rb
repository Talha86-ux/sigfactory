# frozen_string_literal: true

# Counts how far the Lean models reach and what a target application calls,
# and prints one JSON line for the history on the metrics branch.
# It reads files only: it builds no Lean, boots no application, and runs no
# checker. The type counts come in as the CSV that `scarp stats` wrote.
require "json"
require "yaml"
require "csv"
require "prism"
require "time"
require_relative "premises"
require_relative "../dependencies/evidence_check"
require_relative "../contracts/contracts"
require_relative "../targets/last_stage"

module Metrics
  VERIFICATION = File.expand_path("..", __dir__)
  FEATURES = File.join(__dir__, "features")
  # Steps a Lean model has reached, weakest first. A certificate is a Lean
  # file that a Ruby script writes from an observed run and that imports the
  # model, so the model is checked against real inputs, not only proved.
  STAGES = %w[modeled conformed certified].freeze
  # Steps a Rails feature has reached on one target, weakest first.
  FEATURE_STAGES = %w[open shop target].freeze

  def self.lean_models(root)
    # A folder contract keeps its model in its folder (contracts/README.md).
    # Before the area layout every model sat directly in verification/.
    models = (Dir[File.join(root, "lean", "*.lean")] + Dir[File.join(root, "contracts", "**", "*.lean")]).sort
    models = Dir[File.join(root, "*.lean")].sort if models.empty?
    models
  end

  def self.lean(root = VERIFICATION)
    models = lean_models(root)
    sources = Dir[File.join(root, "**", "*.{rb,sh}")].reject { _1.include?("/targets/") || _1.end_with?("_test.rb") }
    texts = sources.to_h { [_1, File.read(_1, encoding: "UTF-8")] }
    folders = folder_stages(File.join(root, "contracts"))
    stages = models.to_h do |path|
      [File.basename(path, ".lean"), folders[File.expand_path(path)] || stage_of(File.basename(path, ".lean"), texts)]
    end
    lean_totals(models).merge(
      stages: STAGES.to_h { |stage| [stage, stages.count { _2 == stage }] },
      by_model: stages
    )
  end

  # The dashboard only needs the totals. Reading each stage also loads
  # the contract implementations, which can need the checker.
  THEOREM = /^\s*(?:private\s+)?(?:theorem|lemma)\s/

  def self.lean_totals(models)
    bodies = models.map { File.read(_1, encoding: "UTF-8") }
    {
      models: models.size,
      theorems: bodies.sum { _1.scan(THEOREM).size },
      sorry: bodies.sum { _1.scan(/\bsorry\b/).size },
      axioms: bodies.sum { _1.scan(/^\s*axiom\s/).size }
    }
  end

  # The theorems of each part of verification/: the rules of the pipeline
  # (`lean`), each gem's contracts (`contracts/gems/<gem>`), the rules on
  # Ruby's own shapes (`contracts/shapes`), and the definitions they share
  # (`contracts/shared`). The project page draws a bar for each part, so a
  # reader sees which libraries the proofs cover.
  def self.lean_theorems_by_part(root, models)
    models.each_with_object(Hash.new(0)) do |path, parts|
      folders = File.dirname(File.expand_path(path)).delete_prefix("#{File.expand_path(root)}/").split("/")
      part = folders.first == "contracts" ? folders.first(folders[1] == "gems" ? 3 : 2).join("/") : folders.first
      parts[part] += File.read(path, encoding: "UTF-8").scan(THEOREM).size
    end.sort.to_h
  end

  # The stage of each model of a folder contract, by its path. No script
  # names such a model and no file of the folder imports it: the pipeline
  # finds the model by the folder, and the form writes the import. So the
  # folder and the head say how far it reaches, as contracts/list.rb asks
  # them. A contract that also uses another contract's model
  # (`certifies_with`) leaves that model's stage as its own folder says.
  def self.folder_stages(root)
    return {} unless File.directory?(root)
    Contracts.all(root).filter_map do |folder|
      model = folder.model or next
      stage =
        if folder.implementation.respond_to?(:certify) then "certified"
        elsif folder.conformance && folder.cases? then "conformed"
        else "modeled"
        end
      [File.expand_path(model), stage]
    end.to_h
  end

  def self.stage_of(name, texts)
    certified = texts.any? { |path, text| path.end_with?(".rb") && text.match?(/\bimport #{name}\b/) }
    return "certified" if certified
    conformed = texts.any? do |path, text|
      (path.end_with?(".rb") && text.match?(/\b#{name}\.o?lean\b/)) ||
        text.match?(%r{lean --run (?:lean/)?#{name}\.lean\s*\|})
    end
    conformed ? "conformed" : "modeled"
  end

  def self.features(target_name, target_dir, lean_stages)
    counts = call_counts(target_dir)
    rows = Dir[File.join(FEATURES, "*.yml")].sort.map do |path|
      spec = YAML.safe_load_file(path)
      calls = Array(spec["calls"]).sum { counts.fetch(_1, 0) } +
        Array(spec["call_suffixes"]).sum { |suffix| counts.sum { |name, n| name.end_with?(suffix) ? n : 0 } }
      models = Array(spec["lean"])
      missing = models - lean_stages.keys
      raise "#{path}: no lean/#{missing.first}.lean" unless missing.empty?
      stage = if models.empty? then "open"
              elsif Array(spec["checked_on"]).include?(target_name) then "target"
              else "shop"
              end
      { id: File.basename(path, ".yml"), feature: spec.fetch("feature"), calls:, stage: }
    end
    used = rows.select { _1[:calls].positive? }
    {
      catalog: rows.size,
      used: used.size,
      stages: FEATURE_STAGES.to_h { |stage| [stage, used.count { _1[:stage] == stage }] },
      calls: FEATURE_STAGES.to_h { |stage| [stage, used.select { _1[:stage] == stage }.sum { _1[:calls] }] },
      by_feature: rows.to_h { [_1[:id], { calls: _1[:calls], stage: _1[:stage] }] }
    }
  end

  # Calls by method name in the target's Ruby under app/ and lib/. A name is
  # not a receiver: `find` on an Array counts as well. ERB is not read.
  def self.call_counts(target_dir)
    counts = Hash.new(0)
    Dir[File.join(target_dir, "{app,lib}", "**", "*.rb")].each do |path|
      queue = [Prism.parse_file(path).value]
      while (node = queue.shift)
        counts[node.name.to_s] += 1 if node.is_a?(Prism::CallNode)
        queue.concat(node.compact_child_nodes)
      end
    end
    counts
  end

  # `scarp stats --format=csv` has one row per file. Only files under app/
  # and lib/ count, so that a change in the checked test files does not move
  # the numbers.
  def self.types(csv_path)
    rows = CSV.read(csv_path, headers: true).select { _1["File"].to_s.match?(%r{\A(?:\./)?(?:app|lib)/}) }
    sum = ->(column) { rows.sum { _1[column].to_i } }
    # A file the checker could not read has no calls in the counts, so the
    # number of such files goes beside them.
    { files: rows.size, unread: rows.count { _1["Status"] != "success" },
      typed: sum.("Typed calls"), untyped: sum.("Untyped calls"), all: sum.("All calls") }
  end

  # What the conformances of one portable check stood on (evidence_check.rb):
  # the states summed over the conformances, how many methods stood on a conformance
  # alone, with a body that nobody read, and how many findings stopped it.
  def self.evidence(folder)
    summary = EvidenceCheck.of(folder)
    { conformances: summary["conformances"], reused: summary["reused"], states: summary["states"], largest_closure: summary["largest_closure"],
      observed: summary["observed"].size, stops: summary["stops"].size }
  end

  # Grades of a contract on one lock, weakest first: its plan is unresolved
  # or a body it reads stands on nothing; a body it reads stands on a conformance
  # alone; every body it reads is reviewed.
  GRADES = %w[stopped conformance reviewed].freeze
  PIPELINE_RUN = File.join(VERIFICATION, "pipeline", "run.sh")
  # A contract writes its plan in pipeline/run.sh as
  # `bundle exec ruby verification/<contract> ... > "$output/<plan>"`,
  # with the arguments on one line or continued with a backslash.
  PLAN_LINE = %r{bundle exec ruby verification/(\S+\.rb)(?:[^>\n]|\\\n)*?> "\$output/([\w.]+)"}

  def self.plans(script = PIPELINE_RUN) = File.read(script).scan(PLAN_LINE).to_h

  def self.unresolved(plan)
    value = JSON.parse(File.read(plan))
    value["unresolved"] if value.is_a?(Hash)
  end

  # One row a contract whose markers reach a method on the lock: its grade,
  # the reason when it stopped, the methods its markers reach, how many of
  # them a conformance it names ran, and those conformances (method_review.rb
  # observed, evidence_check.rb). folder is the evidence folder of a
  # portable check; the plans are beside it. The sums count each method
  # once, as `method_review.rb observed` does.
  def self.contracts(lockfile, cache, folder, plans: self.plans)
    require_relative "../dependencies/method_review"
    rows, = MethodReview.reached(lockfile, cache)
    observed = MethodReview.observed(lockfile, cache, folder, rows:)
    output = File.dirname(File.expand_path(folder))
    reasons = observed.to_h do |row|
      plan = plans[row.contract] && File.join(output, plans[row.contract])
      [row.contract, plan && File.file?(plan) ? unresolved(plan) : nil]
    end
    graded(observed, rows.transform_values(&:digest), MethodReview.read, EvidenceCheck.of(folder), reasons)
  end

  # The grades from what the run left: observed is MethodReview.observed,
  # digests the body of each reached method on the lock, lock the reviewed
  # list, summary EvidenceCheck.of the evidence folder, and reasons the
  # unresolved reason of each contract's plan.
  def self.graded(observed, digests, lock, summary, reasons)
    # A body stands on a conformance alone for the contracts whose question the
    # conformance answered, not for every contract that reads it.
    alone = summary["observed"].to_h { [[_1["key"], _1["digest"]], _1["observers"].keys] }
    contracts = observed.map do |row|
      reviewed = row.methods.select { lock.dig(_1, "reviewed")&.key?(digests.fetch(_1)) }
      reason = reasons[row.contract]
      standing = row.methods.all? { reviewed.include?(_1) || alone.fetch([_1, digests.fetch(_1)], []).include?(row.contract) }
      reason ||= "a body it reads was not read and stands on no conformance" unless standing
      grade = if reason then "stopped" elsif reviewed.size == row.methods.size then "reviewed" else "conformance" end
      { contract: row.contract, grade:, reason:, reached: row.methods.size, run_by_conformance: row.ran.size, conformances: row.conformances || [] }
    end
    contracts.sort_by! { [GRADES.index(_1[:grade]), _1[:contract]] }
    named = observed.select(&:conformances)
    ran = named.flat_map(&:ran).uniq - observed.flat_map { _1.methods - _1.ran }
    { contracts:, grades: GRADES.to_h { |grade| [grade, contracts.count { _1[:grade] == grade }] },
      reached: observed.flat_map(&:methods).uniq.size, run_by_conformance: ran.size }
  end

  # One lock's portable check, from its output folder: the errors and the
  # untyped calls of the last stage of its portable.json, each diagnostic
  # once.
  def self.portable_run(folder)
    last = LastStage.read(folder)
    errors = last.distinct_errors
    untyped = last.untyped
    gems = JSON.parse(File.read(File.join(folder, "gems.json"))).to_s[/"railties-([^"]+)"/, 1]
    summary = EvidenceCheck.of(File.join(folder, "evidence"))
    questions = File.join(folder, "evidence", EvidenceCheck::QUESTIONS)
    { rails: gems, errors:, untyped:,
      questions: File.exist?(questions) ? File.readlines(questions).uniq.size : 0,
      observed: summary["observed"].map { _1["key"] }, stops: summary["stops"] }
  end

  # The same target checked on its pinned lock and on a lock that moves one
  # gem family to another release (neighbour_lock.rb), with no contract
  # changed and no body accepted. The check prints the untyped calls but not
  # the calls in all, so the share that stayed typed is known only when no
  # call became untyped; otherwise it is null and `untyped_added` says how
  # many did.
  def self.bump(pinned, moved)
    added = moved[:untyped] - pinned[:untyped]
    { from: pinned[:rails], to: moved[:rails], pinned: pinned.except(:rails), moved: moved.except(:rails),
      untyped_added: added, errors_added: moved[:errors] - pinned[:errors],
      stayed_typed: added <= 0 ? 1.0 : nil }
  end

  def self.line(target_name:, target_dir:, stats: nil, versions: {}, commit: nil, at: Time.now.utc, root: VERIFICATION, lean_build: nil,
                evidence: nil, bump: nil, contracts: nil)
    lean = lean(root)
    {
      at: at.iso8601,
      sigfactory: commit,
      target: target_dir && { name: target_name, commit: git_head(target_dir) },
      versions:,
      # Whether check.sh built the models and ran their conformances on this run.
      lean: lean.except(:by_model).merge(build: lean_build),
      # How the contracts tie their Lean models to the locked code, by kind
      # (premises.rb): marker lines are the weakest and should fall.
      premises: Premises.counts(root),
      features: target_dir && features(target_name, target_dir, lean.fetch(:by_model)).except(:by_feature),
      types: stats && types(stats),
      # With the lock and cache of the run, each contract's grade beside the sums.
      evidence: evidence && evidence(evidence).merge(contracts ? self.contracts(*contracts, evidence) : {})
    }.merge(bump ? { bump: bump(portable_run(bump.fetch(0)), portable_run(bump.fetch(1))) } : {})
  end

  def self.git_head(dir)
    head = IO.popen(["git", "-C", dir, "rev-parse", "HEAD"], err: File::NULL, &:read).strip
    head.empty? ? nil : head
  end
end

if $PROGRAM_NAME == __FILE__
  require "optparse"
  options = { versions: {} }
  parser = OptionParser.new do |o|
    o.banner = "Usage: ruby verification/metrics/measure.rb --target NAME DIR [--stats CSV] [--commit SHA] [--version KEY=VALUE]... [--lean-build pass|fail] [--evidence DIR [--contracts LOCKFILE,CACHE]] [--bump PINNED_DIR,MOVED_DIR] [--detail]"
    o.on("--target NAME") { options[:target_name] = _1 }
    o.on("--stats CSV") { options[:stats] = _1 }
    o.on("--commit SHA") { options[:commit] = _1 }
    o.on("--version KEY=VALUE") { |pair| key, value = pair.split("=", 2); options[:versions][key] = value }
    o.on("--lean-build RESULT", %w[pass fail]) { options[:lean_build] = _1 }
    o.on("--evidence DIR") { options[:evidence] = _1 }
    o.on("--contracts LOCKFILE,CACHE", Array) do |list|
      abort "--contracts takes the lockfile and the cache of the run" unless list.size == 2
      options[:contracts] = list
    end
    o.on("--bump PINNED_DIR,MOVED_DIR", Array) do |list|
      abort "--bump takes two output folders" unless list.size == 2
      options[:bump] = list
    end
    o.on("--detail") { options[:detail] = true }
  end
  parser.parse!
  dir = ARGV.shift
  abort parser.banner unless dir && options[:target_name]
  abort "--contracts needs --evidence" if options[:contracts] && !options[:evidence]
  if options[:detail]
    lean = Metrics.lean
    puts JSON.pretty_generate(lean: lean, features: Metrics.features(options[:target_name], dir, lean.fetch(:by_model)))
  else
    puts JSON.generate(Metrics.line(target_name: options[:target_name], target_dir: dir, stats: options[:stats],
      versions: options[:versions], commit: options[:commit], lean_build: options[:lean_build], evidence: options[:evidence], bump: options[:bump],
      contracts: options[:contracts]))
  end
end

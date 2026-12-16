# frozen_string_literal: true

# The KPIs of one target in one Targets run, as docs/metrics.md defines
# them. numbers.rb calls it with what the run already holds: its own
# document, the folders renamable.rb wrote, the target's checkout, and the
# checkout of sigfactory. It runs nothing and writes nothing, so a recorded
# run folder gives the same KPIs again.
#
# A KPI that the run cannot give is null, and its group names why under
# "reasons", so a missing number is never read as zero. VERSION goes up
# when a definition changes, so a chart never joins two meanings.

require "json"
require "time"
require_relative "../metrics/measure"

module Kpi
  VERSION = 1

  # Goal 2 of docs/goals.md: the share of the methods whose name is not
  # fixed from outside that the rename tool takes.
  RENAME_GOAL = 0.9

  # Where a run of the target says nothing about a KPI, and why.
  FAILED = "the run failed, so it has no numbers"
  GEM_FAILED = "the gem's run on the copy failed"
  RENAMABLE_FAILED = "renamable.rb failed on the copy"
  NOT_GRADED = "no ledger of graded check lines exists yet"
  BOTH_SWITCHES = "no mode of the run turns on both types_from_bodies and check_templates"
  TEMPLATES = "only the templates mode of a compare run compiles the templates"
  ROUTES = "the checker does not read routes compiled yet"
  NOT_TIMED = "the run does not time sigfactory's own commands yet"
  NO_CHECKOUT = "the kept document has no checkout of the target to read"
  NO_TRUST = "the kept document has no checkout of sigfactory to read"

  # Folders of a checkout that hold no code of the app.
  NOT_THE_APP = %w[vendor node_modules tmp log .git].freeze

  # document: what numbers.rb wrote so far for the target.
  # renamable: renamable.rb's output folder, or nil.
  # target_dir: the target's checkout, at the commit the run measured.
  # trust: Kpi.trust of the sigfactory checkout, the same for every target.
  # finished: when the job ended, to say how long it took.
  def self.of(document, renamable:, target_dir:, trust:, finished: Time.now.utc)
    gem = document["gem"] || {}
    names = document["renamable"] || {}
    own = gem["own_results"] || {}
    ran = document["status"].to_i.zero?
    gem_ok = ran && gem["status"] == 0
    names_ok = ran && names["status"] == 0
    sets = names_ok && renamable ? read_json(File.join(renamable, "refusal_sets.json")) : nil
    calls = names_ok && renamable ? read_json(File.join(renamable, "calls.json")) : nil
    renamable_why = names_ok ? nil : why_not(ran, document["renamable"], RENAMABLE_FAILED, "the run did not run renamable.rb")
    gem_why = gem_ok ? nil : why_not(ran, document["gem"], GEM_FAILED, "the run did not run the gem on a copy")
    {
      "version" => VERSION,
      "rename" => rename(names, renamable_why || missing(names, %w[asked renamable renamable_with_other_assumptions fixed_names free_renamable])),
      "check" => check(gem, own, gem_why || missing(gem, %w[check_lines]) || missing(own, %w[check_lines])),
      "hand_written" => hand_written(target_dir, own, gem_why || missing(own, %w[methods_typed])),
      "types" => types(own, gem_why || missing(own, %w[methods methods_typed ivars ivars_typed untyped_calls])),
      "refusals" => refusals(names, sets, renamable_why || missing(names, %w[refused groups refused_by_reason])),
      "read" => read(target_dir, calls, renamable_why),
      "trust" => trust || { "reasons" => { "all" => NO_TRUST } },
      "speed" => speed(document, finished),
      "health" => { "run" => document["status"], "gem" => gem["status"], "renamable" => names["status"] }
    }
  end

  # A: of all methods, and of the methods whose name is not fixed from
  # outside the code (Refusals.fixed?), how many tydy renames.
  def self.rename(names, why)
    keys = %w[methods fixed_names renamable free_renamable share_of_all share_of_free]
    return nulls(keys, why).merge("goal_share_of_free" => RENAME_GOAL) if why

    methods = names.fetch("asked")
    renamable = names.fetch("renamable") + names.fetch("renamable_with_other_assumptions")
    free = methods - names.fetch("fixed_names")
    { "methods" => methods, "fixed_names" => names.fetch("fixed_names"), "renamable" => renamable,
      "free_renamable" => names.fetch("free_renamable"), "share_of_all" => share(renamable, methods),
      "share_of_free" => share(names.fetch("free_renamable"), free), "goal_share_of_free" => RENAME_GOAL }
  end

  # B: the lines `sigfactory check` prints with every switch on, by
  # verdict. Until a run gives them, the two counts the run has stand
  # beside: every switch off, and types from bodies alone.
  def self.check(gem, own, why)
    graded = %w[lines real false unsure ungraded]
    found = nulls(graded, BOTH_SWITCHES)
    found["reasons"].merge!(%w[real false unsure ungraded].to_h { [_1, NOT_GRADED] })
    if why
      found.merge!("switches_off" => nil, "types_from_bodies" => nil)
      found["reasons"].merge!("switches_off" => why, "types_from_bodies" => why)
      return found
    end

    found.merge("switches_off" => gem.fetch("check_lines"), "types_from_bodies" => own.fetch("check_lines"))
  end

  # C: the lines of signatures the app's authors wrote that the run reads,
  # and the methods sigfactory typed with none of them.
  def self.hand_written(target_dir, own, why)
    found = checkout?(target_dir) ? { "signature_lines" => signature_lines(target_dir) } : nulls(%w[signature_lines], NO_CHECKOUT)
    return merge(found, nulls(%w[methods_typed], why)) if why

    found.merge("methods_typed" => own.fetch("methods_typed"))
  end

  # D: with types from bodies on, the app's own methods and instance
  # variables typed, and the calls still untyped in the checked code.
  def self.types(own, why)
    keys = %w[methods methods_typed ivars ivars_typed untyped_calls]
    return nulls(keys, why) if why

    keys.to_h { [_1, own.fetch(_1)] }
  end

  # E: the refused methods by reason, and how many each kind of blocker
  # alone would free.
  def self.refusals(names, sets, why)
    keys = %w[refused by_group by_reason freed_if_one_kind_went_away]
    return nulls(keys, why) if why

    { "refused" => names.fetch("refused"), "by_group" => names.fetch("groups"), "by_reason" => names.fetch("refused_by_reason"),
      "freed_if_one_kind_went_away" => sets&.fetch("freed_if_one_kind_went_away") }
      .then { |found| sets ? found : found.merge("reasons" => { "freed_if_one_kind_went_away" => "refusal_sets.rb wrote nothing" }) }
  end

  # F: how much of the app's code the checker reads.
  def self.read(target_dir, calls, why)
    found = { "ruby_files" => checkout?(target_dir) ? ruby_files(target_dir).size : nil, "templates" => nil, "templates_compiled" => nil,
              "routes_compiled" => nil, "reasons" => { "templates" => TEMPLATES, "templates_compiled" => TEMPLATES, "routes_compiled" => ROUTES } }
    found["reasons"]["ruby_files"] = NO_CHECKOUT unless checkout?(target_dir)
    if why || calls.nil?
      found["ruby_files_read"] = nil
      found["reasons"]["ruby_files_read"] = why || "renamable.rb wrote no calls.json"
      return found
    end

    found.merge("ruby_files_read" => calls.fetch("files").count { _1["status"] == "typed" && _1["path"].to_s.end_with?(".rb", ".rake") })
  end

  # H: how long the run took. sigfactory's own commands are not timed yet.
  def self.speed(document, finished)
    started = document["started"] && Time.iso8601(document["started"])
    stages = Array(document["stages"])
    { "rbs_cold_seconds" => nil, "rbs_warm_seconds" => nil, "check_seconds" => nil,
      "stage_seconds" => stages.empty? ? nil : stages.sum { _2 }.round(1),
      "job_seconds" => started ? (finished - started).round : nil,
      "reasons" => { "rbs_cold_seconds" => NOT_TIMED, "rbs_warm_seconds" => NOT_TIMED, "check_seconds" => NOT_TIMED }
        .merge(stages.empty? ? { "stage_seconds" => "run.sh wrote no stages.tsv" } : {})
        .merge(started ? {} : { "job_seconds" => "the run says no start time" }) }
  end

  # G: what the gem and verification/ stand on, read from the checkout of
  # sigfactory that the run measured. The premise counts are the ratchet's,
  # which premises.rb --check holds equal to the counts of the checkout.
  def self.trust(root)
    verification = File.join(root, "verification")
    lean = Metrics.lean(verification)
    { "shipped_contracts" => JSON.parse(File.read(File.join(root, "lib/sigfactory/contracts.json"))).fetch("contracts").size,
      "contracts" => File.read(File.join(verification, "contracts/INDEX.md")).scan(/^- Folder: /).size,
      "lean_models" => lean.fetch(:models), "lean_theorems" => lean.fetch(:theorems),
      "lean_sorry" => lean.fetch(:sorry), "lean_axioms" => lean.fetch(:axioms),
      "premises" => JSON.parse(File.read(File.join(verification, "metrics/premises.ratchet.json"))) }
  end

  # The app's Ruby files: what a person's clone holds of its code.
  def self.ruby_files(target_dir)
    return [] unless target_dir && File.directory?(target_dir)

    Dir.glob("**/*.{rb,rake}", base: target_dir).reject { NOT_THE_APP.include?(_1.split("/").first) }.sort
  end

  # Lines of the app's own signature files, outside the folder sigfactory
  # writes, that are neither blank nor a comment.
  def self.signature_lines(target_dir)
    return 0 unless target_dir && File.directory?(target_dir)

    Dir.glob("sig/**/*.rbs", base: target_dir).reject { _1.start_with?("sig/sigfactory/") }.sum do |path|
      File.readlines(File.join(target_dir, path), encoding: "UTF-8").count { !_1.strip.empty? && !_1.lstrip.start_with?("#") }
    end
  end

  def self.checkout?(target_dir) = !target_dir.nil? && File.directory?(target_dir)

  def self.merge(found, more) = found.merge(more, "reasons" => (found["reasons"] || {}).merge(more["reasons"] || {}))

  def self.why_not(ran, step, failed, absent)
    return FAILED unless ran

    step ? failed : absent
  end

  # Why a KPI read from a document is missing: an older script that did
  # not write one of the keys.
  def self.missing(found, keys)
    absent = keys.reject { found.key?(_1) }
    absent.empty? ? nil : "the run's summary has no #{absent.join(", ")}"
  end

  def self.share(part, whole) = whole.positive? ? (part.to_f / whole).round(4) : nil

  def self.nulls(keys, why) = keys.to_h { [_1, nil] }.merge("reasons" => keys.to_h { [_1, why] })

  def self.read_json(path) = File.file?(path) ? JSON.parse(File.read(path, encoding: "UTF-8")) : nil
end

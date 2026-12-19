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
require_relative "ledger"

module Kpi
  VERSION = 1

  # Goal 2 of docs/goals.md: the share of the methods whose name is not
  # fixed from outside that the rename tool takes.
  RENAME_GOAL = 0.9

  # Where a run of the target says nothing about a KPI, and why.
  FAILED = "the run failed, so it has no numbers"
  GEM_FAILED = "the gem's run on the copy failed"
  RENAMABLE_FAILED = "renamable.rb failed on the copy"
  NO_LEDGER = "the run could not read the ledger of graded check lines"
  BOTH_SWITCHES = "the run did not check the target with both types_from_bodies and check_templates on"
  FULL_FAILED = "the check with both switches on failed"
  TESTS_SWITCH = "the run did not check the target's tests with check_tests on"
  TESTS_FAILED = "the check with check_tests on failed"
  TESTS_RENAME = "the run did not rename again after the check with check_tests on"
  TESTS_RENAME_FAILED = "the rename after the check with check_tests on failed"
  NO_DB = "no run turns check_db on yet"
  TEMPLATES = "only the templates mode of a compare run compiles the templates"
  ROUTES = "the checker does not read routes compiled yet"
  NOT_TIMED = "the run does not time sigfactory's own commands yet"
  NO_CHECKOUT = "the kept document has no checkout of the target to read"
  NO_GAMMA = "the run did not split the typed methods by their hypotheses (gamma_split.rb)"
  NO_SLOTS = "the run did not count the typed slots (method results, parameters, instance variables) by kind and by cause"
  NO_TRUST ="the kept document has no checkout of sigfactory to read"

  # Folders of a checkout that hold no code of the app.
  NOT_THE_APP = %w[vendor node_modules tmp log .git].freeze

  # document: what numbers.rb wrote so far for the target.
  # renamable: renamable.rb's output folder, or nil.
  # target_dir: the target's checkout, at the commit the run measured.
  # trust: Kpi.trust of the sigfactory checkout, the same for every target.
  # finished: when the job ended, to say how long it took.
  # full_check: the diagnostics of full_check.rb, or nil when the run did
  # not check with both switches on.
  # full_check_tests: the places in test/ and spec/ of full_check.rb
  # --tests, or nil when the run did not check the tests.
  # ledger: the entries of the ledger of graded check lines, or nil when
  # the run could not read it.
  def self.of(document, renamable:, target_dir:, trust:, finished: Time.now.utc, full_check: nil, full_check_tests: nil, ledger: nil)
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
    checked = check(gem, own, gem_why || missing(gem, %w[check_lines]) || missing(own, %w[check_lines]),
                    full: document["full_check"], diagnostics: full_check, ledger:, target: document["target"], target_dir:)
    tests = all_on(document["full_check_tests"], full_check_tests, ledger, document["target"], target_dir, absent: TESTS_SWITCH, failed: TESTS_FAILED)
    {
      "version" => VERSION,
      "rename" => rename(names, renamable_why || missing(names, %w[asked renamable renamable_with_other_assumptions fixed_names free_renamable])),
      "check" => checked,
      "check_tests" => tests,
      "everything_on" => everything_on(document, checked, tests, ran),
      "hand_written" => hand_written(target_dir, own, gem_why || missing(own, %w[methods_typed])),
      "types" => types(own, gem_why || missing(own, %w[methods methods_typed ivars ivars_typed untyped_calls])),
      "gamma" => gamma(gem["gamma"], gem_why || (gem["gamma"] ? nil : NO_GAMMA)),
      "slots" => slots(gem["slots"], gem_why || (gem["slots"] ? nil : NO_SLOTS)),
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

  # A and B with everything on that a run turns on at once: types from
  # bodies, templates and tests, with the rename stage reading the tests
  # and the compiled templates of that check (renamable_tests). The daily
  # run makes all of it already, so this reads the numbers and runs no pass
  # of its own. Its check lines are the app's lines and the tests' lines
  # together, with each count summed only where both sides have it. Its
  # seconds are what the second rename adds to the job.
  ALL_ON = %w[types_from_bodies check_templates check_tests].freeze
  ALL_ON_STEPS = ["job: rename_tests", "job: renamable_tests"].freeze

  def self.everything_on(document, checked, tests, ran)
    names = document["renamable_tests"]
    why = if !ran then FAILED
          elsif names.nil? then TESTS_RENAME
          elsif names["status"] != 0 then TESTS_RENAME_FAILED
          else missing(names, %w[asked renamable renamable_with_other_assumptions fixed_names free_renamable])
          end
    found = rename(names || {}, why)
    reasons = found.delete("reasons") || {}
    found["switches"] = ALL_ON
    (Ledger::VERDICTS + %w[lines places ungraded]).each do |key|
      both = [checked[key], tests[key]]
      found["check_#{key}"] = both.all? ? both.sum : nil
      reasons["check_#{key}"] = checked.dig("reasons", key) || tests.dig("reasons", key) unless both.all?
    end
    steps = Array(document["stages"]).select { ALL_ON_STEPS.include?(_1.first) }
    found["seconds"] = steps.size == ALL_ON_STEPS.size ? steps.sum { _2 }.round(1) : nil
    reasons["seconds"] = "the run did not time the rename after the check with check_tests on" if steps.size != ALL_ON_STEPS.size
    found["check_db"] = nil
    reasons["check_db"] = NO_DB
    found.merge("reasons" => reasons)
  end

  # B: the lines `sigfactory check` prints with every switch on, and its
  # places by the verdict the ledger gives them (Ledger.count). Beside
  # them stand the two counts the run has had longer: every switch off,
  # and types from bodies alone.
  def self.check(gem, own, why, full: nil, diagnostics: nil, ledger: nil, target: nil, target_dir: nil)
    found = all_on(full, diagnostics, ledger, target, target_dir)
    if why
      found.merge!("switches_off" => nil, "types_from_bodies" => nil)
      found["reasons"] = (found["reasons"] || {}).merge("switches_off" => why, "types_from_bodies" => why)
      return found
    end

    found.merge("switches_off" => gem.fetch("check_lines"), "types_from_bodies" => own.fetch("check_lines"))
  end

  # B, tests: the same counts of the places in test/ and spec/ with
  # check_tests on too. They stay apart from the app's lines until they
  # are graded, so the goal-1 numbers do not move with ungraded lines.
  def self.all_on(full, diagnostics, ledger, target, target_dir, absent: BOTH_SWITCHES, failed: FULL_FAILED)
    counted = %w[lines places]
    graded = Ledger::VERDICTS + ["ungraded"]
    why = if full.nil? then absent
          elsif full["status"] != 0 || diagnostics.nil? then failed
          end
    return nulls(counted + graded, why) if why

    found = full.slice(*counted)
    why = if ledger.nil? then NO_LEDGER
          elsif !checkout?(target_dir) then NO_CHECKOUT
          end
    return merge(found, nulls(graded, why)) if why

    found.merge(Ledger.count(diagnostics, target:, checkout: Ledger::Checkout.new(target_dir), entries: ledger))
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

  # D2: the methods the gem types, split by what they stand on: the booted
  # app's facts and the core and standard library signatures alone
  # (unconditional), or also a hypothesis a shipped contract assumes
  # (conditional). gamma_split.rb counts them.
  def self.gamma(found, why)
    keys = %w[methods_typed unconditional conditional hypotheses typed_only_withdrawn]
    return nulls(keys, why) if why

    keys.to_h { [_1, found.fetch(_1)] }
  end

  # D3: the slots of the app's own code that can hold a type (each method's
  # result, each parameter, each instance variable), how many have one, by
  # kind, by what the typed ones stand on, and, for each cause that keeps a
  # slot untyped, how many slots it keeps untyped and how many it alone
  # keeps untyped: the slots that would get a type if that cause went away.
  SLOT_KINDS = %w[results parameters ivars].freeze

  def self.slots(found, why)
    keys = %w[total typed by_kind gamma causes]
    return nulls(keys, why) if why

    # The split by hypotheses can be missing while the counts stand; the
    # tool then says why in its reasons.
    gamma = found["gamma"]&.slice("unconditional", "conditional")
    { "total" => found.fetch("total"), "typed" => found.fetch("typed"),
      "by_kind" => SLOT_KINDS.to_h { [_1, found.fetch("by_kind").fetch(_1).slice("total", "typed")] },
      "gamma" => gamma,
      "causes" => found.fetch("causes").map { _1.slice("cause", "untyped", "freed_alone") } }
      .then { |kept| gamma ? kept : kept.merge("reasons" => { "gamma" => found.dig("reasons", "gamma") || "the run did not split the typed slots by their hypotheses" }) }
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

  # The start of the name of a stages.tsv line that the Targets job writes
  # for one of its own steps after run.sh.
  JOB_STEP = "job: "

  # H: how long the run took. sigfactory's own commands are not timed yet.
  def self.speed(document, finished)
    started = document["started"] && Time.iso8601(document["started"])
    # The job's steps after run.sh (gem_app, rename, renamable, ...) are in
    # stages.tsv as "job: <step>" lines; the KPI stays the sum of run.sh's
    # steps, as docs/metrics.md defines it, so its history keeps one meaning.
    stages = Array(document["stages"]).reject { _1.first.start_with?(JOB_STEP) }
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
  #
  # Only a new run needs the measurement code. Keep the require
  # here so keep_runs.rb reads a saved document with Ruby alone.
  def self.trust(root)
    require_relative "../metrics/measure"
    verification = File.join(root, "verification")
    models = Metrics.lean_models(verification)
    lean = Metrics.lean_totals(models)
    shipped = JSON.parse(File.read(File.join(root, "lib/sigfactory/contracts.json"))).fetch("contracts")
    { "shipped_contracts" => shipped.size,
      # A shipped contract's name starts with its gem: "activerecord/record_finders: ...".
      "shipped_contracts_by_gem" => shipped.map { _1.fetch("name")[%r{\A[^/]+}] }.tally.sort.to_h,
      "contracts" => File.read(File.join(verification, "contracts/INDEX.md")).scan(/^- Folder: /).size,
      "lean_models" => lean.fetch(:models), "lean_theorems" => lean.fetch(:theorems),
      "lean_theorems_by_part" => Metrics.lean_theorems_by_part(verification, models),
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

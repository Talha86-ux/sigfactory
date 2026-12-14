# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "evidence_check"

# Folders of run evidence written by hand in the shape run_evidence.rb
# writes, for an invented gem, paper.
class EvidenceCheckTest < Minitest::Test
  SCRIPT = File.expand_path("evidence_check.rb", __dir__)
  FOLD = "paper lib/paper/sheet.rb Paper::Sheet#fold@0"

  def facts(states, displaced: {}, ran_unlisted: [], methods: 10, judged: "reached")
    { "ruby" => "ruby 3.4.10",
      "definitions" => { "judged" => judged, "states" => states, "displaced" => displaced },
      "closure" => { "form" => TreeDigest.form_name, "digest" => "0" * 64, "methods" => methods, "listed" => 1, "ran_unlisted" => ran_unlisted, "in_no_def" => 0 } }
  end

  def folder(runs)
    Dir.mktmpdir do |dir|
      runs.each { |name, facts| File.write(File.join(dir, "#{name}.json"), JSON.generate(facts)) }
      yield dir
    end
  end

  def check(dir, *args) = Open3.capture3(RbConfig.ruby, SCRIPT, dir, *args)

  def test_a_method_that_ran_with_two_bodies_in_one_conformance_stops_the_run
    run = facts({ "active" => 1 })
    run["closure"]["two_bodies"] = [FOLD]
    stops = EvidenceCheck.summary({ "fold_conformance" => run })["stops"]
    assert_equal ["fold_conformance: #{FOLD}: ran with two bodies in the conformance's processes"], stops
  end

  def test_evidence_digested_in_another_form_stops_with_one_line
    run = facts({ "active" => 1 }, ran_unlisted: [FOLD])
    run["closure"].delete("form")
    stops = EvidenceCheck.summary({ "fold_conformance" => run })["stops"]
    assert_equal ["fold_conformance: digested in the form of tokens, not #{TreeDigest.form_name}"], stops
  end

  def test_sums_the_states_and_passes_when_every_method_is_covered
    runs = { "fold_conformance" => facts({ "active" => 2, "absent" => 1 }, methods: 30),
             "cut_conformance" => facts({ "active" => 1, "unsettled" => 1 }, methods: 40) }
    folder(runs) do |dir|
      summary = EvidenceCheck.summary(EvidenceCheck.read(dir))
      assert_equal({ "active" => 3, "displaced" => 0, "unreached" => 0, "unlisted" => 0, "inactive" => 0, "absent" => 1, "unsettled" => 1 }, summary["states"])
      assert_equal({ "conformance" => "cut_conformance", "methods" => 40 }, summary["largest_closure"])
      out, err, status = check(dir)
      assert status.success?, err
      assert_equal "run evidence: 2 conformances; active 3, displaced 0, unreached 0, unlisted 0, inactive 0, absent 1, unsettled 1\n", out
    end
  end

  def test_counts_the_conformances_kept_from_an_earlier_run
    kept = facts({ "active" => 1 }).merge("reused_from" => { "time" => "2026-12-14T00:00:00Z", "commit" => "0" * 40 })
    runs = { "fold_conformance" => kept, "cut_conformance" => facts({ "active" => 1 }) }
    folder(runs) do |dir|
      out, err, status = check(dir)
      assert status.success?, err
      assert_equal "run evidence: 2 conformances (1 kept from an earlier run, conformance_cache.rb); active 2, displaced 0, unreached 0, unlisted 0, inactive 0, absent 0, unsettled 0\n", out
      out, = check(dir, "--json")
      assert_equal 1, JSON.parse(out).fetch("reused")
    end
  end

  def test_stops_on_a_displaced_method_and_on_one_that_ran_unlisted
    runs = { "fold_conformance" => facts({ "displaced" => 1 }, displaced: { FOLD => "defined again at sheet.rb:9" }),
             "cut_conformance" => facts({ "unlisted" => 1 }, ran_unlisted: [FOLD]) }
    folder(runs) do |dir|
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "premise stopped: fold_conformance: #{FOLD}: defined again at sheet.rb:9"
      assert_includes err, "premise stopped: cut_conformance: #{FOLD}: ran with a body that is not on the list"
      out, _, status = check(dir, "--json")
      assert status.success?
      assert_equal 2, JSON.parse(out)["stops"].size
    end
  end

  # A body nobody read: the lookup left a question, and the closure of the
  # conformance the contract names answers it.
  def test_a_question_is_answered_by_the_closure_of_a_conformance_the_contract_names
    body = "d" * 64
    question = { key: FOLD, digest: body, gem: "paper-1.1.0", markers: ["halves = size / 2"], observers: { "paper/folded.rb" => ["fold_conformance"] } }
    runs = { "fold_conformance" => facts({ "unlisted" => 1 }, ran_unlisted: [FOLD]), "cut_conformance" => facts({ "unlisted" => 1 }, ran_unlisted: [FOLD]) }
    folder(runs) do |dir|
      File.write(File.join(dir, "questions.jsonl"), "#{JSON.generate(question)}\n" * 2)
      File.write(File.join(dir, "fold_conformance.closure"), "#{FOLD} #{body}\n")
      File.write(File.join(dir, "cut_conformance.closure"), "#{FOLD} #{body}\n")
      out, err, status = check(dir)
      assert status.success?, err
      assert_includes out, "observed: #{FOLD} (dddddddddddd) stands on a conformance alone: paper/folded.rb by fold_conformance\n"
      assert_equal [{ "key" => FOLD, "digest" => body, "observers" => { "paper/folded.rb" => ["fold_conformance"] } }], EvidenceCheck.of(dir)["observed"]

      # Another contract reads the method too, and its conformance did not run it.
      File.write(File.join(dir, "questions.jsonl"), JSON.generate(question.merge(observers: { "paper/creased.rb" => ["crease_conformance"] })), mode: "a")
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "premise stopped: paper/creased.rb: #{FOLD}: nobody read the body dddddddddddd, and crease_conformance did not run it"
      assert_empty EvidenceCheck.of(dir)["observed"]
    end
  end

  def test_a_question_does_not_cover_another_body_or_a_conformance_that_ran_none
    body = "d" * 64
    question = { key: FOLD, digest: body, gem: "paper-1.1.0", markers: ["halves = size / 2"], observers: { "paper/folded.rb" => ["fold_conformance"] } }
    # The installed file is not the archive's: the conformance ran another body.
    folder("fold_conformance" => facts({ "displaced" => 0 }, ran_unlisted: [FOLD])) do |dir|
      File.write(File.join(dir, "questions.jsonl"), JSON.generate(question))
      File.write(File.join(dir, "fold_conformance.closure"), "#{FOLD} #{'e' * 64}\n")
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "premise stopped: fold_conformance: #{FOLD}: ran with a body that is not on the list"
      assert_includes err, "premise stopped: paper/folded.rb: #{FOLD}: nobody read the body dddddddddddd, and fold_conformance did not run it"
    end
    # The conformance did not reach the method at all.
    folder("fold_conformance" => facts({ "active" => 1 })) do |dir|
      File.write(File.join(dir, "questions.jsonl"), JSON.generate(question))
      File.write(File.join(dir, "fold_conformance.closure"), "")
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "fold_conformance did not run it"
    end
  end

  def test_stops_when_a_conformance_judged_the_whole_list
    folder("fold_conformance" => facts({ "active" => 1 }, judged: "listed")) do |dir|
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "premise stopped: fold_conformance: judged \"listed\", not \"reached\""
    end
  end

  def test_an_empty_folder_fails
    Dir.mktmpdir do |dir|
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "no run evidence"
    end
  end
end

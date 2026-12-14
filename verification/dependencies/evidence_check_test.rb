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
      "closure" => { "digest" => "0" * 64, "methods" => methods, "listed" => 1, "ran_unlisted" => ran_unlisted, "in_no_def" => 0 } }
  end

  def folder(runs)
    Dir.mktmpdir do |dir|
      runs.each { |name, facts| File.write(File.join(dir, "#{name}.json"), JSON.generate(facts)) }
      yield dir
    end
  end

  def check(dir, *args) = Open3.capture3(RbConfig.ruby, SCRIPT, dir, *args)

  def test_sums_the_states_and_passes_when_every_method_is_covered
    runs = { "fold_replay" => facts({ "active" => 2, "absent" => 1 }, methods: 30),
             "cut_replay" => facts({ "active" => 1, "unsettled" => 1 }, methods: 40) }
    folder(runs) do |dir|
      summary = EvidenceCheck.summary(EvidenceCheck.read(dir))
      assert_equal({ "active" => 3, "displaced" => 0, "unreached" => 0, "unlisted" => 0, "inactive" => 0, "absent" => 1, "unsettled" => 1 }, summary["states"])
      assert_equal({ "replay" => "cut_replay", "methods" => 40 }, summary["largest_closure"])
      out, err, status = check(dir)
      assert status.success?, err
      assert_equal "run evidence: 2 replays; active 3, displaced 0, unreached 0, unlisted 0, inactive 0, absent 1, unsettled 1\n", out
    end
  end

  def test_stops_on_a_displaced_method_and_on_one_that_ran_unlisted
    runs = { "fold_replay" => facts({ "displaced" => 1 }, displaced: { FOLD => "defined again at sheet.rb:9" }),
             "cut_replay" => facts({ "unlisted" => 1 }, ran_unlisted: [FOLD]) }
    folder(runs) do |dir|
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "premise stopped: fold_replay: #{FOLD}: defined again at sheet.rb:9"
      assert_includes err, "premise stopped: cut_replay: #{FOLD}: ran with a body that is not on the list"
      out, _, status = check(dir, "--json")
      assert status.success?
      assert_equal 2, JSON.parse(out)["stops"].size
    end
  end

  def test_stops_when_a_replay_judged_the_whole_list
    folder("fold_replay" => facts({ "active" => 1 }, judged: "listed")) do |dir|
      _, err, status = check(dir)
      refute status.success?
      assert_includes err, "premise stopped: fold_replay: judged \"listed\", not \"reached\""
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

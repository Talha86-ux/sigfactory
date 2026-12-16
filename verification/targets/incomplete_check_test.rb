# frozen_string_literal: true

# Exercise stored checks without running an application. A missing verdict
# cannot count as a refusal, and an unread file cannot count as clean.
require "minitest/autorun"
require "tmpdir"
require_relative "numbers"
require_relative "compare"

class IncompleteCheckTest < Minitest::Test
  STOP = { "path" => "spec/parcel_spec.rb", "id" => "Sigfactory::NotChecked" }.freeze
  READ = { "path" => "spec/box_spec.rb", "id" => "Ruby::NoMethod" }.freeze

  def test_only_a_nonempty_list_of_stops_loses_its_count
    Dir.mktmpdir do |dir|
      file = File.join(dir, "check.json")
      [[], [READ], [STOP, READ], [STOP], [STOP, STOP]].each do |rows|
        saved = JSON.generate("diagnostics" => rows)
        File.write(file, saved)
        found = Numbers.full_diagnostics(file:, status: 0)
        result = Numbers.full_numbers(0, found)
        if rows.include?(READ) || rows.empty?
          assert_equal rows.size, result.fetch("lines")
        else
          refute_equal 0, result.fetch("status")
          refute result.key?("lines")
        end
        assert_equal saved, File.read(file)
      end
    end
  end

  def test_no_requested_methods_and_missing_answers_are_different
    Dir.mktmpdir do |folder|
      read = -> { Numbers.renamable_numbers(folder:, status: 0).fetch("status") }
      refute_equal 0, read.call
      summary = File.join(folder, "summary.json")
      File.write(summary, JSON.generate("asked" => 0))
      assert_equal 0, read.call
      File.write(summary, JSON.generate("asked" => 2))
      refute_equal 0, read.call
      File.open(File.join(folder, "verdicts.jsonl"), "w") do |file|
        file.sync = true
        file.puts JSON.generate(["Parcel#pack", true, []])
        refute_equal 0, read.call
        file.puts JSON.generate(["Box#wrap", false, ["unknown receiver"]])
        assert_equal 0, read.call
      end
    end
  end

  def test_duplicate_and_unfinished_verdicts_cannot_replace_an_answer
    Dir.mktmpdir do |folder|
      file = File.join(folder, "verdicts.jsonl")
      answer = JSON.generate(["Parcel#pack", true, []])
      [answer, "[", JSON.generate(["Box#wrap", nil, []])].each do |last|
        File.write(file, "#{answer}\n#{last}\n")
        refute Numbers.complete_verdicts?(file, 2)
      end
    end
  end

  def test_a_failed_stage_on_either_side_stops_the_comparison
    run = { "status" => 0, "target" => "shop", "sigfactory" => "abcdef0", "full_check" => { "status" => 0 } }
    assert_empty Numbers.missing(run)
    %w[full_check full_check_tests renamable renamable_tests].each do |stage|
      stopped = run.merge(stage => { "status" => 1 })
      refute_empty Numbers.missing(stopped)
      [run, stopped].permutation.each do |pair|
        lines = Compare.documents_lines(*pair)
        assert_equal 2, lines.size
        assert_includes lines.last, "not comparable: #{stage}"
      end
    end
  end
end

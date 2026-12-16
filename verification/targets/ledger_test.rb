# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "hegel"
require "fileutils"
require "json"
require "open3"
require_relative "ledger"

# The ledger on an invented shop: a graded place keeps its verdict while
# the code around it stays, wherever its line moves, and loses it when
# the code changes.
class LedgerTest < Minitest::Test
  include Hegel::Syntax::Methods

  CRATE = <<~RUBY
    class Crate
      def weight
        grams.round
      end
    end
  RUBY

  HEADER = %w[target path line code message verdict cause ticket column source].join("\t")

  def comment(*rows) = "Folder app 1-#{rows.size}\n\n```tsv\n#{HEADER}\n#{rows.map { "#{_1.join("\t")}\n" }.join}```\n"

  def row(line: 3, message: "no grams", verdict: "false", source: "grams.round", column: 4)
    ["parcels", "app/models/crate.rb", line, "Ruby::NoMethod", message, verdict, "callback self", "12", column, source]
  end

  def diagnostic(line, message = "no grams", column: 4)
    { "path" => "app/models/crate.rb", "line" => line, "column" => column, "id" => "Ruby::NoMethod", "message" => message }
  end

  def shop(dir, text = CRATE)
    FileUtils.mkdir_p("#{dir}/parcels/app/models")
    File.write("#{dir}/parcels/app/models/crate.rb", text)
    Ledger::Checkout.new("#{dir}/parcels")
  end

  def add(dir, text, at: "2026-12-16T00:00:00Z")
    entries, refused = Ledger.grade(Ledger.tables(text), target: "parcels", checkout: Ledger::Checkout.new("#{dir}/parcels"), by: "grader", at:)
    [Ledger.merge(Ledger.read("#{dir}/ledger.jsonl"), entries).tap { Ledger.write("#{dir}/ledger.jsonl", _1) }, refused]
  end

  def count(dir, diagnostics)
    Ledger.count(diagnostics, target: "parcels", checkout: Ledger::Checkout.new("#{dir}/parcels"), entries: Ledger.read("#{dir}/ledger.jsonl"))
  end

  def test_every_place_keeps_one_grade
    Dir.mktmpdir do |dir|
      shop(dir)
      entries, = add(dir, comment(row, row(message: "type needed", verdict: "asks")))
      diagnostics = [diagnostic(3), diagnostic(3, "type needed"), diagnostic(3, "different")]
      Hegel.test(test_cases: 30, seed: 10) do |tc|
        sizes = diagnostics.map { tc.draw(integers(min_value: 0, max_value: 8)) }
        places = diagnostics.zip(sizes).flat_map { |place, size| [place] * size }
        counts = Ledger.count(places, target: "parcels", checkout: Ledger::Checkout.new("#{dir}/parcels"), entries:)
        assert_equal sizes, counts.values_at("false", "asks", "ungraded")
        assert_equal places.size, counts.values.sum
      end
    end
  end

  def test_a_request_for_a_type_still_needs_a_matching_place
    Dir.mktmpdir do |dir|
      shop(dir, "class Crate\n  def labels\n    names = []\n  end\nend\n")
      code = "Ruby::UnannotatedEmptyCollection"
      message = "Empty array doesn't have type annotation"
      place = diagnostic(3, message).merge("id" => code)
      grade = row(message:, source: "names = []", verdict: "asks")
      grade[3] = code
      grade[6] = "needs an element type"
      _, refused = add(dir, comment(grade))
      assert_empty refused
      assert_equal [1, 0], count(dir, [place]).values_at("asks", "false")
      grade[5] = "false"
      add(dir, comment(grade))
      assert_equal [1, 0], count(dir, [place]).values_at("asks", "false")
      shop(dir, "class Crate\n  def labels\n    values = []\n  end\nend\n")
      assert_equal [0, 1], count(dir, [place]).values_at("asks", "ungraded")
    end
  end

  def test_a_line_that_moved_keeps_its_verdict
    Dir.mktmpdir do |dir|
      shop(dir)
      entries, refused = add(dir, comment(row))
      assert_empty refused
      assert_equal [["app/models/crate.rb", 3, "false", "callback self", "12", "grader", "grams.round"]],
                   entries.map { _1.values_at("path", "line", "verdict", "cause", "ticket", "graded_by", "source") }

      shop(dir, "# A crate.\n\nmodule Parcels\n#{CRATE.gsub(/^/, "  ")}end\n")
      assert_equal({ "real" => 0, "false" => 1, "unsure" => 0, "asks" => 0, "ungraded" => 0 }, count(dir, [diagnostic(6, column: 6)]),
                   "three lines down and two columns in, the place is the same")
    end
  end

  def test_a_line_that_changed_is_ungraded
    Dir.mktmpdir do |dir|
      shop(dir)
      add(dir, comment(row))
      shop(dir, CRATE.sub("grams.round", "grams.round(2)"))
      assert_equal 1, count(dir, [diagnostic(3)])["ungraded"]
      shop(dir, CRATE.sub("def weight", "def mass"))
      assert_equal 1, count(dir, [diagnostic(3)])["ungraded"], "a change next to the line changes the key too"
      shop(dir)
      assert_equal 1, count(dir, [diagnostic(3, "no kilos")])["ungraded"], "another message is another place"
      assert_equal 1, count(dir, [diagnostic(3, column: 9)])["ungraded"], "another column is another place"
      assert_equal 1, count(dir, [diagnostic(3).merge("path" => "app/models/box.rb")])["ungraded"], "a file the checkout lacks"
      assert_equal 1, count(dir, [diagnostic(3)])["false"]
    end
  end

  # A template's place with no known line is keyed by its whole file.
  def test_a_place_with_no_line_stands_on_the_whole_file
    Dir.mktmpdir do |dir|
      shop(dir)
      _, refused = add(dir, comment(row(line: 0, column: 0, source: "[unmapped] grams.round", verdict: "unsure")))
      assert_empty refused
      assert_equal 1, count(dir, [diagnostic(0, column: 0)])["unsure"]
      shop(dir, "#{CRATE}# packed\n")
      assert_equal 1, count(dir, [diagnostic(0, column: 0)])["ungraded"], "a change anywhere in the file"
    end
  end

  def test_a_place_graded_again_takes_the_new_verdict
    Dir.mktmpdir do |dir|
      shop(dir)
      add(dir, comment(row))
      entries, = add(dir, comment(row(verdict: "real")), at: "2026-12-17T00:00:00Z")
      assert_equal [["real", "2026-12-17T00:00:00Z"]], entries.map { _1.values_at("verdict", "graded_at") }
    end
  end

  def test_a_row_that_does_not_fit_the_checkout_is_refused
    Dir.mktmpdir do |dir|
      shop(dir)
      entries, refused = add(dir, comment(row(source: "grams.floor"), row(verdict: "maybe"), row(line: 9),
                                          row.tap { _1[0] = "crates" }, row(message: "no volume")))
      assert_equal ["the checkout's line is not the graded source", "verdict \"maybe\" is not one of real, false, unsure, asks",
                    "the checkout's app/models/crate.rb has no line 9", "another target"], refused.map { _1["why"] }
      assert_equal ["no volume"], entries.map { _1["message"] }
    end
  end

  def test_one_place_with_two_verdicts_is_an_error
    Dir.mktmpdir do |dir|
      shop(dir)
      error = assert_raises(ArgumentError) { add(dir, comment(row, row(verdict: "real"))) }
      assert_match "one key, two verdicts", error.message
      assert_raises(ArgumentError) { Ledger.tables("```tsv\ntarget\tpath\n```\n") }
    end
  end

  def test_the_command_adds_a_comment_and_lists_what_is_left
    Dir.mktmpdir do |dir|
      shop(dir)
      script = File.join(__dir__, "ledger.rb")
      _, err, status = Open3.capture3(RbConfig.ruby, script, "add", "#{dir}/ledger.jsonl", "parcels", "#{dir}/parcels", "--by", "grader",
                                      stdin_data: comment(row))
      assert status.success?, err
      assert_match "graded 1, refused 0; the ledger holds 1 (was 0)", err

      File.write("#{dir}/full_check.json", JSON.generate("diagnostics" => [diagnostic(3), diagnostic(2, "no weight", column: 6)]))
      out, err, status = Open3.capture3(RbConfig.ruby, script, "ungraded", "#{dir}/ledger.jsonl", "parcels", "#{dir}/parcels", "#{dir}/full_check.json")
      assert status.success?, err
      assert_equal "```tsv\n#{HEADER}\nparcels\tapp/models/crate.rb\t2\tRuby::NoMethod\tno weight\t\t\t\t6\tdef weight\n```\n", out
      assert_equal 1, Ledger.tables(out).size, "the list reads back as a table to grade"
    end
  end
end

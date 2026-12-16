# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "dashboard"

# The page and the badges from invented lines of kpi.jsonl: a number, a
# number the run does not have, and a failed run.
class DashboardTest < Minitest::Test
  def test_a_request_for_a_type_counts_as_graded
    counts = { "places" => 4, "real" => 1, "false" => 0, "unsure" => 1, "asks" => 1, "ungraded" => 1 }
    assert_equal [0.75, nil], Dashboard.graded.call("check" => counts)
  end

  def line(run, targets) = "#{JSON.generate("run" => run, "sigfactory" => "a" * 40, "targets" => targets)}\n"

  def kpi(share, false_lines: nil)
    { "version" => 1, "rename" => { "share_of_free" => share },
      "check" => { "false" => false_lines, "reasons" => false_lines ? {} : { "false" => "no ledger of graded check lines exists yet" } },
      "trust" => { "lean_theorems" => 12, "lean_sorry" => 0, "lean_axioms" => 0 } }
  end

  def history
    line("2026-12-14T0100Z-aaaaaaa", "parcels" => { "status" => 0, "kpi" => kpi(0.4) }, "crates" => { "status" => 0, "kpi" => kpi(0.5) }) +
      line("2026-12-15T0100Z-bbbbbbb", "parcels" => { "status" => 0, "kpi" => kpi(0.45) }, "crates" => { "status" => 0, "kpi" => kpi(0.5) }) +
      line("2026-12-15T0900Z-ccccccc", "parcels" => { "status" => 0, "kpi" => kpi(0.5) }, "crates" => { "status" => 1, "kpi" => nil })
  end

  def test_the_latest_value_with_its_changes_and_the_goal_line
    page = Dashboard.page(Dashboard.runs(history))

    assert_includes page, %(runs/2026-12-15T0900Z-ccccccc/parcels.json">50%</a>)
    assert_includes page, "+5 pt</td>"
    assert_includes page, "+10 pt</td>"
    assert_includes page, "goal 90%"
  end

  def test_everything_on_is_a_goal_beside_the_usual_share
    on = kpi(0.4).merge("everything_on" => { "share_of_free" => 0.55 })
    page = Dashboard.page(Dashboard.runs(line("2026-12-16T0100Z-ddddddd", "parcels" => { "status" => 0, "kpi" => on })))
    chart = page[page.index("Goal 2 with everything on")..][0, 1500]

    assert_includes chart, ">55%</a>"
    assert_includes Dashboard.page(Dashboard.runs(history)), "the run wrote no everything_on.share_of_free"
  end

  def test_a_failed_run_is_a_mark_and_a_missing_number_says_why
    page = Dashboard.page(Dashboard.runs(history))

    assert_includes page, "failed: the run failed (exit 1)"
    assert_includes page, "crates, 2026-12-15T0900Z-ccccccc: the run failed (exit 1)"
    assert_includes page, "not measured: no ledger of graded check lines exists yet"
    refute_match(/false check lines.*>0</m, page[page.index("Goal 1: false check lines")..][0, 400])
  end

  def test_the_badges_take_the_first_target_that_has_the_number
    Dir.mktmpdir do |dir|
      Dashboard.build(history, dir)
      rename = JSON.parse(File.read("#{dir}/badge-rename.json"))
      false_lines = JSON.parse(File.read("#{dir}/badge-false-lines.json"))

      assert_equal "50%", rename["message"]
      assert_equal "orange", rename["color"]
      assert_equal "not measured", false_lines["message"]
      assert_equal "12", JSON.parse(File.read("#{dir}/badge-theorems.json"))["message"]
      assert File.file?("#{dir}/index.html")
    end
  end

  def test_no_run_yet_is_a_page_that_says_so
    assert_includes Dashboard.page([]), "No run has written KPIs yet."
  end

  def test_text_from_a_line_is_escaped
    page = Dashboard.page(Dashboard.runs(line("2026-12-15T0100Z-aaaaaaa", "p" => { "status" => 0, "kpi" => {
      "check" => { "false" => nil, "reasons" => { "false" => "<b>" } } } })))

    assert_includes page, "&lt;b&gt;"
    refute_includes page, "<b>"
  end
end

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

  def kpi(typed, share: 0.4, false_lines: nil)
    { "version" => 1, "rename" => { "share_of_free" => share },
      "types" => { "methods" => 100, "methods_typed" => typed },
      "everything_on" => { "check_false" => false_lines,
                           "reasons" => false_lines ? {} : { "check_false" => "no ledger of graded check lines exists yet" } },
      "trust" => { "lean_theorems" => 12, "lean_sorry" => 0, "lean_axioms" => 0 } }
  end

  def history
    line("2026-12-14T0100Z-aaaaaaa", "parcels" => { "status" => 0, "kpi" => kpi(40) }, "crates" => { "status" => 0, "kpi" => kpi(50) }) +
      line("2026-12-15T0100Z-bbbbbbb", "parcels" => { "status" => 0, "kpi" => kpi(45) }, "crates" => { "status" => 0, "kpi" => kpi(50) }) +
      line("2026-12-15T0900Z-ccccccc", "parcels" => { "status" => 0, "kpi" => kpi(50) }, "crates" => { "status" => 1, "kpi" => nil })
  end

  def chart(page, title) = page[page.index("<strong>#{title}</strong>")..][0, 6000]

  def test_the_latest_value_with_its_change_over_a_day
    found = chart(Dashboard.page(Dashboard.runs(history)), "Methods with a type")

    assert_includes found, %(runs/2026-12-15T0900Z-ccccccc/parcels.json">50%</a>)
    assert_includes found, "+10 pt</td>"
  end

  def test_a_share_shows_the_counts_it_is_made_of
    page = Dashboard.page(Dashboard.runs(history))
    found = chart(page, "Methods with a type")

    assert_includes found, %(<th class="num">count</th>)
    assert_includes found, %(parcels.json">50%</a></td><td class="num">50 of 100</td>)
    assert_includes found, "parcels: 50% (50 of 100)", "the hover says the counts too"
    refute_includes page[page.index(%(id="check-false"))..][0, 3000], %(<th class="num">count</th>), "a count has no column of counts"
  end

  def test_a_failed_run_keeps_the_value_of_the_run_before
    page = Dashboard.page(Dashboard.runs(history))
    found = chart(page, "Methods with a type")

    assert_includes page, "The latest run failed on crates."
    assert_includes found, %(runs/2026-12-15T0100Z-bbbbbbb/crates.json">50%</a> <span class="dim">(12-15 01:00 UTC)</span>)
    assert_includes found, "crates: failed"
    assert_includes page, %(<td class="bad">failed 1</td>)
  end

  def test_a_missing_number_says_why
    assert_includes chart(Dashboard.page(Dashboard.runs(history)), "False findings"),
                    "not measured: no ledger of graded check lines exists yet"
  end

  def test_the_rename_goal_stays_folded_with_its_goal_line
    page = Dashboard.page(Dashboard.runs(history))
    kept = page[page.index("<details")..]

    assert_includes kept, "Rename (goal 2)"
    assert_includes kept, "goal 90%"
    assert_includes kept, %(parcels.json">40%</a>)
  end

  def test_at_most_ten_charts
    assert_operator Dashboard::SECTIONS.sum { _1.last.size } + Dashboard::KEPT.last.size, :<=, 10
  end

  def test_the_badges_take_the_first_target_that_has_the_number
    Dir.mktmpdir do |dir|
      Dashboard.build(history, dir)
      typed = JSON.parse(File.read("#{dir}/badge-typed-methods.json"))
      false_lines = JSON.parse(File.read("#{dir}/badge-false-lines.json"))

      assert_equal "50%", typed["message"]
      assert_equal "not measured", false_lines["message"]
      assert_equal "40%", JSON.parse(File.read("#{dir}/badge-rename.json"))["message"]
      assert_equal "12", JSON.parse(File.read("#{dir}/badge-theorems.json"))["message"]
      assert File.file?("#{dir}/index.html")
    end
  end

  def test_the_evidence_splits_into_parts_from_the_newest_run_that_has_them
    split = { "lean_theorems" => 12, "lean_theorems_by_part" => { "lean" => 3, "contracts/gems/activerecord" => 9 },
              "shipped_contracts" => 4, "shipped_contracts_by_gem" => { "devise" => 1, "activerecord" => 3 } }
    page = Dashboard.page(Dashboard.runs(history + line("2026-12-16T0100Z-ddddddd", "parcels" => { "status" => 0, "kpi" => { "trust" => split } }) +
                                         line("2026-12-16T0900Z-eeeeeee", "parcels" => { "status" => 0, "kpi" => kpi(50) })))
    theorems = page[page.index('id="trust-theorems"')..]
    contracts = page[page.index('id="trust-shipped"')...page.index('id="trust-theorems"')]

    assert_includes theorems, "By gem and by rule <span class=\"dim\">(12-16 01:00 UTC)</span>"
    assert_includes theorems, %(<th scope="rowgroup" colspan="2">Gems <span class="dim">(1)</span></th><td class="num">9</td>)
    assert_includes theorems, %(<th scope="rowgroup" colspan="2">Rules <span class="dim">(1)</span></th><td class="num">3</td>)
    assert_operator theorems.index(">Gems <"), :<, theorems.index(">activerecord<"), "a gem sits under the heading of the gems"
    assert_operator theorems.index(">activerecord<"), :<, theorems.index(">Rules <"), "the rules follow the gems"
    assert_operator theorems.index(">Rules <"), :<, theorems.index(">Rules of the pipeline<"), "a rule sits under the heading of the rules"
    refute_includes contracts, "rowgroup", "a list of gems alone has no headings"
    assert_includes theorems, %(<button type="button" class="about-open" popovertarget="about-lean">Rules of the pipeline)
    assert_includes theorems, %(<div id="about-lean" class="about" popover>)
    assert_includes theorems, %(href="https://github.com/meganemura/sigfactory/tree/main/verification/lean")
    refute_includes theorems, %(popovertarget="about-contracts-gems-activerecord"), "a gem has no explanation"
    assert_equal Dashboard::RULES.keys.sort, %w[contracts/shapes contracts/shared lean], "every rule part has one"
    assert_includes theorems, %(<span style="width: 33.3%"></span></td><td class="num">3</td>)
    assert_includes contracts, %(title="devise: 1")
    refute_includes Dashboard.page(Dashboard.runs(history)), "By gem", "a run that wrote only the total shows no list"
  end

  def test_what_the_types_stand_on_comes_from_the_newest_run_that_split_them
    split = kpi(50).merge("gamma" => { "methods_typed" => 40, "unconditional" => 30, "conditional" => 10 })
    page = Dashboard.page(Dashboard.runs(history + line("2026-12-16T0100Z-ddddddd", "parcels" => { "status" => 0, "kpi" => split })))
    found = page[page.index('id="types-methods"')...page.index('id="types-untyped-calls"')]

    assert_includes found, "What the gem's types stand on"
    assert_includes found, %(<span class="sure" style="width: 75.0%"></span><span class="assumed" style="width: 25.0%"></span>)
    assert_includes found, "30 + 10 = 40"
    refute_includes found, ">crates</th><td class=\"stack\"", "a target with no split has no row"
    refute_includes Dashboard.page(Dashboard.runs(history)), "What the gem", "no run split them yet"
  end

  def slots(typed, causes)
    { "total" => 100, "typed" => typed,
      "by_kind" => { "results" => { "total" => 50, "typed" => typed - 10 }, "parameters" => { "total" => 30, "typed" => 6 }, "ivars" => { "total" => 20, "typed" => 4 } },
      "gamma" => { "unconditional" => typed - 15, "conditional" => 15 }, "causes" => causes }
  end

  def test_the_type_slots_lead_the_page_with_their_kinds_footing_and_causes
    parcels = kpi(50).merge("slots" => slots(40, [{ "cause" => "Redefined", "untyped" => 30, "freed_alone" => 12 },
                                                  { "cause" => "Dynamic finders", "untyped" => 5, "freed_alone" => 5 }]))
    crates = kpi(50).merge("slots" => slots(60, [{ "cause" => "Redefined", "untyped" => 10, "freed_alone" => 2 }]))
    page = Dashboard.page(Dashboard.runs(history + line("2026-12-16T0100Z-ddddddd", "parcels" => { "status" => 0, "kpi" => parcels },
                                                                                  "crates" => { "status" => 0, "kpi" => crates })))
    hero = page[page.index('class="heroes"')...page.index('<section><h2>')]
    found = page[page.index('id="types-slots"')...page.index('id="types-methods"')]

    assert_operator hero.index("Type slots with a type"), :<, hero.index("False findings"), "the slots lead"
    assert_includes hero, "(phase 2 70%, phase 3 100%)"
    assert_includes hero, "40 of 100"
    assert_includes found, ">phase 2 70%</text>"
    assert_includes found, ">phase 3 100%</text>"
    assert_includes found, %(<td class="num" title="Parameters: 6 of 30, 12-16 01:00 UTC">6 of 30</td>)
    assert_includes found, %(<span class="sure" style="width: 25.0%"></span><span class="assumed" style="width: 15.0%"></span>)
    assert_includes found, "25 + 15 of 100"
    causes = found[found.index("What would raise it")..]
    assert_operator causes.index(">Redefined<"), :<, causes.index(">Dynamic finders<"), "the cause that frees the most comes first"
    assert_includes causes, %(<th scope="row" class="cause">Redefined</th><td class="num">+2</td><td class="num">+12</td><td class="num dim">40</td>)
    assert_includes causes, %(<th scope="row" class="cause">Dynamic finders</th><td class="num dim">–</td><td class="num">+5</td>)
    refute_includes Dashboard.page(Dashboard.runs(history)), "What would raise it", "no run counted the slots yet"
  end

  def test_slots_with_no_split_say_why_and_many_causes_fold
    many = (1..20).map { { "cause" => "cause #{format('%02d', _1)}", "untyped" => 30 - _1, "freed_alone" => 30 - _1 } }
    parcels = kpi(50).merge("slots" => slots(40, many).merge("gamma" => nil, "reasons" => { "gamma" => "no split yet" }))
    page = Dashboard.page(Dashboard.runs(history + line("2026-12-16T0100Z-ddddddd", "parcels" => { "status" => 0, "kpi" => parcels })))
    found = page[page.index('id="types-slots"')...page.index('id="types-methods"')]

    assert_includes found, "not measured: no split yet"
    assert_includes found, "5 more causes"
    assert_operator found.index(">cause 15<"), :<, found.index("5 more causes")
    assert_operator found.index("5 more causes"), :<, found.index(">cause 16<")
  end

  # A run whose commit holds a merged change still awaiting review is
  # preliminary: the official value stays in front, the preliminary one
  # stands beside it, and the chart draws it dashed and hollow.
  def test_a_run_after_a_change_awaiting_review_is_preliminary
    runs = Dashboard.runs(history + line("2026-12-16T0100Z-ddddddd", "parcels" => { "status" => 0, "kpi" => kpi(70) }))
    pending = [{ "merge_commit_sha" => "m1", "merged_at" => "2026-12-15T23:00:00Z" },
               { "merge_commit_sha" => "m2", "merged_at" => "2026-12-15T23:30:00Z" }]
    # m1 is known to be in no run's commit; m2's place is unknown, so its merge time decides.
    ancestor = ->(sha, _commit) { sha == "m1" ? false : nil }
    marked = Dashboard.standing(runs, pending, ancestor:)
    assert_equal [0, 0, 0, 1], marked.map(&:pending)

    page = Dashboard.page(marked)
    found = chart(page, "Methods with a type")
    assert_includes found, %(parcels.json">50%</a>), "the official value leads"
    assert_includes found, "preliminary <a"
    assert_includes found, "(1 awaiting review)"
    assert_includes found, %(class="line early s2")
    assert_includes found, %(class="dot early s2")
    assert_includes page, "Its commit holds 1 merged change awaiting review, so its numbers are preliminary"
    assert_equal [0, 0, 0, 0], Dashboard.standing(runs, [], ancestor:).map(&:pending), "nothing pending, all official"
    refute_includes Dashboard.page(runs), "preliminary", "without the list every run is official"
  end

  def test_the_page_ends_with_the_related_projects
    [Dashboard.page([]), Dashboard.page(Dashboard.runs(history))].each do |page|
      related = page[page.index('id="related"')..]

      assert_includes related, %(<a href="https://github.com/meganemura/tydy">tydy</a>: )
      refute_includes related, "<section", "nothing comes after it"
      footer = page[page.index('<footer class="foot">')..]
      assert_operator page.index('id="related"'), :<, page.index("<footer"), "but the footer"
      assert_includes footer, %(<a href="https://github.com/meganemura">meganemura</a>)
    end
  end

  def test_no_run_yet_is_a_page_that_says_so
    assert_includes Dashboard.page([]), "No run has written KPIs yet."
  end

  def test_text_from_a_line_is_escaped
    page = Dashboard.page(Dashboard.runs(line("2026-12-15T0100Z-aaaaaaa", "p" => { "status" => 0, "kpi" => {
      "everything_on" => { "check_false" => nil, "reasons" => { "check_false" => "<b>" } } } })))

    assert_includes page, "&lt;b&gt;"
    refute_includes page, "<b>"
  end
end

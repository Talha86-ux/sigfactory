# frozen_string_literal: true

require "minitest/autorun"
require "json"
require_relative "slots"

# The slots of a results file: each kind counted, a refusal counted as its
# own cause, and a slot that lost its type to another slot counted under
# that slot's cause, alone only when nothing else holds it.
class SlotsTest < Minitest::Test
  RESULTS = {
    "methods" => [
      { "owner" => "::A", "name" => "typed", "singleton" => false, "type" => "::Integer" },
      { "owner" => "::A", "name" => "made", "singleton" => false, "reason" => "the checker read no def of it, as with define_method or a file the check does not read, so sigfactory leaves its result untyped" },
      { "owner" => "::A", "name" => "uses", "singleton" => false, "reason" => "the value its body ends with (`made + 1`) is untyped because the result of `made` on line 3 is untyped (the def at app/a.rb:2), so sigfactory leaves its result untyped" },
      { "owner" => "::A", "name" => "outside", "singleton" => false, "reason" => "the value its body ends with (`request.path`) is untyped because the result of `request.path` on line 5 is untyped (the def at app/a.rb:4), so sigfactory leaves its result untyped" },
    ],
    "variables" => [
      { "owner" => "::A", "name" => "@x", "reason" => "instance_variable_set at app/a.rb:9 writes @x on an object the checker does not follow, so sigfactory leaves it untyped" },
      { "owner" => "::AView", "name" => "@x", "reason" => "A leaves @x untyped, so sigfactory leaves it untyped" },
    ],
    "parameters" => [
      { "owner" => "::A", "method" => "uses", "parameter" => "n", "type" => "::Integer" },
    ],
  }.freeze

  def test_counts_and_causes
    report = Slots.report(RESULTS)
    assert_equal 7, report["total"]
    assert_equal 2, report["typed"]
    assert_equal({ "results" => { "total" => 4, "typed" => 1 }, "parameters" => { "total" => 1, "typed" => 1 }, "ivars" => { "total" => 2, "typed" => 0 } }, report["by_kind"])
    causes = report["causes"].to_h { [_1["cause"], [_1["untyped"], _1["freed_alone"]]] }
    assert_equal [2, 2], causes.fetch("def the checker does not read (define_method, unread file)")
    assert_equal [2, 2], causes.fetch("instance_variable_set on an object the checker does not follow")
    assert_equal [1, 1], causes.fetch("library method with no type: path")
    assert_nil report["gamma"]
    assert_equal Slots::NO_GAMMA, report.dig("reasons", "gamma")
  end

  def test_a_slot_held_by_two_causes_is_freed_by_neither_alone
    results = {
      "methods" => [
        { "owner" => "::A", "name" => "m", "singleton" => false, "reason" => "the checker read no def of it, so sigfactory leaves its result untyped" },
        { "owner" => "::B", "name" => "m", "singleton" => false, "reason" => "a local it reads is written again in a block (…), so sigfactory leaves its result untyped" },
        { "owner" => "::C", "name" => "both", "singleton" => false, "reason" => "the value its body ends with (`x.m`) is untyped because the result of `m` on line 2 is untyped (the def at app/c.rb:1), so sigfactory leaves its result untyped" },
      ],
    }
    causes = Slots.report(results)["causes"].to_h { [_1["cause"], [_1["untyped"], _1["freed_alone"]]] }
    assert_equal [2, 1], causes.fetch("def the checker does not read (define_method, unread file)")
    assert_equal [2, 1], causes.fetch("local written again in a block, loop, or rescue")
  end
  # With gamma_split.rb's split, a typed method result is unconditional or
  # conditional by its key, and every other typed slot is unsplit.
  def test_gamma_from_a_split
    split = { "methods" => { "unconditional" => [], "conditional" => [{ "method" => "::A#typed", "gamma" => ["H"] }] } }
    report = Slots.report(RESULTS, split)
    assert_equal({ "unconditional" => 0, "conditional" => 1, "unsplit" => 1 }, report["gamma"])
    assert_equal Slots::UNSPLIT, report.dig("reasons", "gamma")
  end
  # With the rounds ledger, a slot reaches every untyped slot its def read,
  # not only the one name its reason gives, so it is freed by neither of
  # two causes alone.
  def test_links_from_the_ledger
    results = {
      "methods" => [
        { "owner" => "::A", "name" => "m", "singleton" => false, "reason" => "the checker read no def of it, so sigfactory leaves its result untyped" },
        { "owner" => "::B", "name" => "n", "singleton" => false, "reason" => "a local it reads is written again in a block (…), so sigfactory leaves its result untyped" },
        { "owner" => "::C", "name" => "both", "singleton" => false, "reason" => "the value its body ends with (`a.m + b.n`) is untyped because the result of `m` on line 2 is untyped (the def at app/c.rb:1), so sigfactory leaves its result untyped" },
      ],
    }
    ledger = Slots.ledger("row_id\tlayer\tassumes\tdeps\tkind\ttype\treason\nm:::C#both\t0\t\tm:::A#m,m:::B#n,sig:::Integer#+\tmethod\t\t\n")
    text = Slots.report(results)["causes"].to_h { [_1["cause"], _1["freed_alone"]] }
    read = Slots.report(results, nil, ledger)["causes"].to_h { [_1["cause"], _1["freed_alone"]] }
    assert_equal 2, text.fetch("def the checker does not read (define_method, unread file)")
    assert_equal 1, read.fetch("def the checker does not read (define_method, unread file)")
    assert_equal 1, read.fetch("local written again in a block, loop, or rescue")
  end
end

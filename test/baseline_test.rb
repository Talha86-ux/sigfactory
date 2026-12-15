# frozen_string_literal: true

require "test_helper"
require "sigfactory/baseline"

# The shelf: what goes on it, what a run prints against it, and what it
# holds that a run no longer has.
class BaselineTest < Minitest::Test
  def diagnostic(path, line, message, id: "Ruby::NoMethod", kind: nil)
    Sigfactory::Diagnostic.new(path: path, line: line, column: 4, severity: "error", id: id, message: message,
                             model: kind && "Order", kind: kind, name: nil, suggestion: nil, nil_read: nil)
  end

  def entry(path, message, count, id: "Ruby::NoMethod")
    Sigfactory::Baseline::Entry.new(path: path, id: id, message: message, count: count)
  end

  def test_the_shelf_counts_each_diagnostic_sigfactory_did_not_rewrite_by_path_id_and_message
    shelf = Sigfactory::Baseline.of([
      diagnostic("b.rb", 3, "no method x"),
      diagnostic("a.rb", 9, "no method y"),
      diagnostic("b.rb", 7, "no method x"),
      diagnostic("a.rb", 1, "Order has no column nte.", id: "Ruby::UnresolvedOverloading", kind: "missing_column"),
      diagnostic("a.rb", 2, "no method y", id: "Ruby::FallbackAny")
    ])
    assert_equal [entry("a.rb", "no method y", 1, id: "Ruby::FallbackAny"), entry("a.rb", "no method y", 1), entry("b.rb", "no method x", 2)],
                 shelf.entries
    assert_equal 4, shelf.size
  end

  def test_a_run_prints_what_the_shelf_does_not_hold_and_every_rewritten_diagnostic
    shelf = Sigfactory::Baseline.new(entries: [entry("a.rb", "no method y", 1)])
    rewritten = diagnostic("a.rb", 1, "no method y", kind: "missing_column")
    other = diagnostic("a.rb", 4, "no method z")
    result = shelf.apply([rewritten, diagnostic("a.rb", 2, "no method y"), other])
    assert_equal [[rewritten, other], 1, 0], [result.printed, result.hidden, result.stale]
  end

  # A read that can be nil before the record is saved is in the model's
  # words and is still the checker's finding, so the shelf holds it.
  def test_the_shelf_holds_a_read_that_can_be_nil_before_the_record_is_saved
    read = diagnostic("a.rb", 2, "Order#total can be nil here.", kind: "unsaved_read")
    shelf = Sigfactory::Baseline.of([read, diagnostic("a.rb", 3, "Order has no column nte.", kind: "missing_column")])
    assert_equal [entry("a.rb", "Order#total can be nil here.", 1)], shelf.entries
    later = diagnostic("a.rb", 9, "Order#total can be nil here.", kind: "unsaved_read")
    result = shelf.apply([read, later])
    assert_equal [[later], 1, 0], [result.printed, result.hidden, result.stale]
  end

  def test_more_occurrences_than_the_shelf_holds_print_the_last_ones_in_the_file
    shelf = Sigfactory::Baseline.new(entries: [entry("a.rb", "no method x", 2)])
    found = [9, 2, 30, 14].map { diagnostic("a.rb", _1, "no method x") }
    result = shelf.apply(found)
    assert_equal [[30, 14], 2, 0], [result.printed.map(&:line), result.hidden, result.stale]
  end

  def test_an_entry_that_occurs_less_often_is_stale_by_the_difference
    shelf = Sigfactory::Baseline.new(entries: [entry("a.rb", "no method x", 3), entry("b.rb", "gone", 2)])
    result = shelf.apply([diagnostic("a.rb", 5, "no method x")])
    assert_equal [[], 1, 4], [result.printed, result.hidden, result.stale]
  end

  def test_a_line_that_moved_stays_on_the_shelf
    found = [diagnostic("a.rb", 3, "no method x"), diagnostic("a.rb", 8, "no method x"), diagnostic("b.rb", 1, "no method y")]
    shelf = Sigfactory::Baseline.of(found)
    result = shelf.apply(found.map { _1.with(line: _1.line + 1) })
    assert_equal [[], 3, 0], [result.printed, result.hidden, result.stale]
  end

  # A partial run checked some files only, so it cannot know whether an
  # entry of another file still occurs.
  def test_a_run_of_some_paths_judges_only_their_entries
    shelf = Sigfactory::Baseline.new(entries: [entry("a.rb", "no method x", 2), entry("b.rb", "no method y", 1)])
    result = shelf.apply([diagnostic("a.rb", 5, "no method x")], paths: ["a.rb"])
    assert_equal [[], 1, 1], [result.printed, result.hidden, result.stale]
    result = shelf.apply([diagnostic("b.rb", 5, "no method y")], paths: ["b.rb"])
    assert_equal [[], 1, 0], [result.printed, result.hidden, result.stale]
  end

  def test_the_json_holds_one_entry_per_line_and_reads_back
    shelf = Sigfactory::Baseline.new(entries: [entry("a.rb", "no `x`", 2), entry("b.rb", "済み", 1)])
    assert_equal <<~JSON, shelf.to_json
      {
        "sigfactory": 2,
        "diagnostics": [
          {"path":"a.rb","id":"Ruby::NoMethod","message":"no `x`","count":2},
          {"path":"b.rb","id":"Ruby::NoMethod","message":"済み","count":1}
        ]
      }
    JSON
    assert_equal shelf, Sigfactory::Baseline.parse(shelf.to_json)
    assert_equal %({\n  "sigfactory": 2,\n  "diagnostics": []\n}\n), Sigfactory::Baseline.of([]).to_json
  end

  def test_a_baseline_that_does_not_fit_names_the_place
    {
      "[]" => "expected an object, got Array",
      %({"sigfactory": 1, "diagnostics": []}) => "format 1, but this sigfactory reads format 2",
      %({"sigfactory": 2}) => "diagnostics: expected an array",
      %({"sigfactory": 2, "diagnostics": [{"path": "a.rb", "id": "x", "message": 3, "count": 1}]}) => "diagnostics[0].message: expected a string",
      %({"sigfactory": 2, "diagnostics": [{"path": "a.rb", "id": "x", "message": "m", "count": 0}]}) => "diagnostics[0].count: expected a positive integer"
    }.each do |text, message|
      assert_equal message, assert_raises(Sigfactory::Baseline::Invalid) { Sigfactory::Baseline.parse(text) }.message
    end
    assert_match(/\Anot JSON/, assert_raises(Sigfactory::Baseline::Invalid) { Sigfactory::Baseline.parse("{") }.message)
  end
end

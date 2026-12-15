# frozen_string_literal: true

require "test_helper"
require "sigfactory/baseline"
require "hegel"

# Whatever the diagnostics, a shelf written from a run hides that run
# whole, hides it still when its lines move, prints exactly what was added
# to it, and counts as stale exactly what was taken away from it.
class BaselinePropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 200, seed: 7 }.freeze

  PATHS = ["app/a.rb", "app/b.rb", "sig/c.rbs"].freeze
  IDS = ["Ruby::NoMethod", "Ruby::FallbackAny", "RBS::UnknownTypeName"].freeze
  MESSAGES = ["Type `::A` does not have method `x`", "no `y`", "済み", %(say "z"), "no method x"].freeze

  def diagnostic(tc)
    kind = tc.draw(optional(sampled_from(%w[missing_column wrong_type])))
    Sigfactory::Diagnostic.new(
      path: tc.draw(sampled_from(PATHS)), line: tc.draw(integers(min_value: 1, max_value: 40)),
      column: tc.draw(integers(min_value: 0, max_value: 9)), severity: "error", id: tc.draw(sampled_from(IDS)),
      message: tc.draw(sampled_from(MESSAGES)), model: kind && "Order", kind: kind, name: nil, suggestion: nil, nil_read: nil
    )
  end

  def diagnostics(tc, max_size: 12) = Array.new(tc.draw(integers(min_value: 0, max_value: max_size))) { diagnostic(tc) }

  def keys(diagnostics) = diagnostics.reject(&:kind).map { Sigfactory::Baseline.key(_1) }.tally

  def test_grouping_keeps_each_place_and_shelves_each_group_once
    Hegel.test(**SETTINGS) do |tc|
      rows = diagnostics(tc).each_with_index.map do |row, index|
        row.with(line: index + 1, kind: nil, id: "Ruby::NoMethod", nil_read: tc.draw(optional(sampled_from(%w[a b]))))
      end
      reads = Sigfactory::NilReads.new(rows)
      entries = reads.entries(reads.firsts)
      assert_equal rows.map(&:to_h), entries.map { _1.except(:finding_id, :folded_into) }
      expected = rows.uniq { _1.nil_read ? [_1.path, _1.nil_read] : _1.line }
      assert_equal expected, reads.firsts
      assert_equal expected.size, Sigfactory::Baseline.of(reads.firsts).size
    end
  end

  def test_a_shelf_hides_the_run_it_was_written_from
    Hegel.test(**SETTINGS) do |tc|
      found = diagnostics(tc)
      result = Sigfactory::Baseline.of(found).apply(found)
      assert_equal found.select(&:kind), result.printed
      assert_equal [found.count { !_1.kind }, 0], [result.hidden, result.stale]
    end
  end

  def test_a_shelf_still_hides_the_run_when_each_file_moves_by_some_lines
    Hegel.test(**SETTINGS) do |tc|
      found = diagnostics(tc)
      moves = PATHS.to_h { [_1, tc.draw(integers(min_value: -40, max_value: 40))] }
      result = Sigfactory::Baseline.of(found).apply(found.map { _1.with(line: _1.line + moves.fetch(_1.path)) })
      assert_equal [found.count(&:kind), 0], [result.printed.size, result.stale]
    end
  end

  def test_what_is_added_to_a_run_is_exactly_what_is_printed
    Hegel.test(**SETTINGS) do |tc|
      found = diagnostics(tc)
      added = diagnostics(tc, max_size: 6)
      result = Sigfactory::Baseline.of(found).apply(tc.draw(permutations(found + added)))
      assert_equal keys(added), keys(result.printed)
      assert_equal (found + added).count(&:kind), result.printed.count(&:kind)
      assert_equal 0, result.stale
    end
  end

  def test_what_is_taken_from_a_run_is_exactly_what_is_stale
    Hegel.test(**SETTINGS) do |tc|
      found = diagnostics(tc)
      kept = tc.draw(subsequences(found))
      result = Sigfactory::Baseline.of(found).apply(kept)
      assert_equal kept.select(&:kind), result.printed
      assert_equal found.count { !_1.kind } - kept.count { !_1.kind }, result.stale
    end
  end

  def test_a_shelf_reads_back_from_its_json
    Hegel.test(**SETTINGS) do |tc|
      shelf = Sigfactory::Baseline.of(diagnostics(tc))
      assert_equal shelf, Sigfactory::Baseline.parse(shelf.to_json)
    end
  end
end

# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/unsaved"
require_relative "../unsaved_test"

# Callbacks drawn from the made-up parcel model's, in any order and any
# number: the walk reaches the same code whatever the order, more
# callbacks never reach less, and each note sits on a line of the code it
# is for, where the line has nothing after the parameters. Every method
# the facts place in the text is reached or taken to run on a saved
# record, and never both.
class UnsavedPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 200, seed: 11 }.freeze

  BASE = UnsavedTest.new("callbacks")

  def all_callbacks = BASE.unsaved.callbacks

  def spans(callbacks)
    model = BASE.model(BASE.unsaved.with(callbacks:))
    Sigfactory::Unsaved.reached(UnsavedTest::FILES, [model]).to_set { [_1.path, _1.first, _1.last] }
  end

  def test_the_walk_reaches_the_same_code_in_any_order_and_more_with_more
    Hegel.test(**SETTINGS) do |tc|
      chosen = tc.draw(arrays(sampled_from(all_callbacks), max_size: 6))
      shuffled = tc.draw(permutations(chosen))
      extra = tc.draw(sampled_from(all_callbacks))
      assert_equal spans(chosen), spans(shuffled)
      assert spans(chosen).subset?(spans(chosen + [extra]))
    end
  end

  def test_each_method_is_reached_or_taken_to_run_on_a_saved_record
    methods = BASE.unsaved.defined.values.to_set { [_1.path, _1.line] }
    Hegel.test(**SETTINGS) do |tc|
      chosen = tc.draw(arrays(sampled_from(all_callbacks), max_size: 6))
      model = BASE.model(BASE.unsaved.with(callbacks: chosen))
      reached = Sigfactory::Unsaved.reached(UnsavedTest::FILES, [model])
      walked = reached.to_set { [_1.path, _1.first] } & methods
      taken = Sigfactory::Unsaved.taken(UnsavedTest::FILES, [model], reached).map { [_1.path, _1.first] }
      assert_equal taken.uniq, taken
      assert_empty walked & taken
      assert_equal methods, walked | taken
    end
  end

  def test_a_note_sits_on_a_line_of_its_code_with_nothing_after_the_parameters
    Hegel.test(**SETTINGS) do |tc|
      chosen = tc.draw(arrays(sampled_from(all_callbacks), max_size: 6))
      model = BASE.model(BASE.unsaved.with(callbacks: chosen))
      reached = Sigfactory::Unsaved.reached(UnsavedTest::FILES, [model])
      notes, left = Sigfactory::Unsaved.notes(UnsavedTest::FILES, reached)
      assert_equal reached.map { [_1.path, _1.first, _1.last] }.uniq.size, notes.size + left.size
      notes.each do |note|
        assert reached.any? { _1.path == note.path && note.line.between?(_1.first, _1.last - 1) }, note.inspect
        assert_match(/(\)|\bdo(\s*\|[^|]*\|)?|def \w+[=?]?)\s*\z/, UnsavedTest::FILES.fetch(note.path).lines.fetch(note.line - 1).chomp)
      end
    end
  end
end

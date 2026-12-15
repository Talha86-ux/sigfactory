# frozen_string_literal: true

require "test_helper"
require "sigfactory/bodies"

# The defs of a text and the place of a marker in one of them.
class BodiesTest < Minitest::Test
  SHEET = <<~RUBY
    module Paper
      class Sheet
        attr_reader :size

        def fold(times)
          halves = size / 2
          times.times { crease(halves) }
          self
        end

        def crease(at)
          return if at.zero?
          marks << at
        end

        def crease(at, deep)
          marks << [at, deep]
        end

        def self.blank = new

        class << self
          def ruled(lines)
            new.tap { _1.rule(lines) }
          end
        end
      end
    end
  RUBY

  def digests(source) = Sigfactory::Bodies.of(source).to_h { [_1.key, _1.digest] }

  def find(marker, **) = Sigfactory::Bodies.find(SHEET, marker, **)

  def line_of(text) = SHEET.lines.index { _1.strip == text } + 1

  def test_a_key_is_the_nesting_the_name_and_the_place_among_defs_of_that_name
    assert_equal ["Paper::Sheet#fold@0", "Paper::Sheet#crease@0", "Paper::Sheet#crease@1", "Paper::Sheet.blank@0",
                  "Paper::Sheet::<<self#ruled@0"], Sigfactory::Bodies.of(SHEET).map(&:key)
  end

  def test_a_method_covers_its_lines_and_its_bytes
    fold = Sigfactory::Bodies.of(SHEET).first
    assert_equal [line_of("def fold(times)"), line_of("self") + 1], [fold.first, fold.last]
    assert_equal "def fold(times)", SHEET.byteslice(fold.range).lines.first.chomp
    assert_nil fold.reason
  end

  def test_a_changed_token_changes_the_digest_of_its_method_alone
    changed = digests(SHEET.sub("size / 2", "size / 3"))
    before = digests(SHEET)
    refute_equal before.fetch("Paper::Sheet#fold@0"), changed.fetch("Paper::Sheet#fold@0")
    assert_equal before.except("Paper::Sheet#fold@0"), changed.except("Paper::Sheet#fold@0")
  end

  def test_a_plain_marker_is_the_first_line_that_is_the_text
    assert_equal line_of("halves = size / 2") - 1, find("halves = size / 2")
    assert_nil find("size / 2")
    assert_equal line_of("halves = size / 2") - 1, find("size / 2", part: true)
    assert_nil find("a note", part: true)
    assert_nil Sigfactory::Bodies.find("# marks << at\n", "marks << at", part: true)
  end

  def test_a_scoped_marker_is_looked_up_in_its_method_alone
    assert_equal line_of("marks << at") - 1, find("Paper::Sheet#crease: marks << at")
    assert_nil find("Paper::Sheet#fold: marks << at")
    assert_equal line_of("marks << [at, deep]") - 1, find("Paper::Sheet#crease@1: marks << [at, deep]")
    assert_nil find("Paper::Sheet#crease: marks << [at, deep]")
    assert_equal line_of("new.tap { _1.rule(lines) }") - 1, find("Paper::Sheet::<<self#ruled: new.tap { _1.rule(lines) }")
    assert_equal line_of("def self.blank = new") - 1, find("Paper::Sheet.blank: def self.blank = new")
    assert_nil find("Paper::Sheet#tear: halves = size / 2")
    # A line of Ruby with a colon in it is not taken for a scoped marker.
    assert_nil Sigfactory::Bodies::SCOPED.match("rescue ActiveRecord::RecordNotFound: nil")
    assert_nil Sigfactory::Bodies::SCOPED.match("def fold(times: 1)")
  end

  def test_a_line_in_a_class_body_is_in_no_method
    assert_nil Sigfactory::Bodies.around(SHEET, line_of("attr_reader :size"))
    assert_equal "Paper::Sheet#fold@0", Sigfactory::Bodies.around(SHEET, line_of("halves = size / 2")).key
  end

  # A value no def holds, such as a callback chain's terminator, is held
  # to the one lambda that starts on the line Ruby names for it.
  def test_the_one_lambda_on_a_line_has_a_digest_of_its_own
    text = <<~RUBY
      included do
        define_callbacks :run,
                         terminator: ->(job, result) { result.call; job.halted? },
                         skip_after_callbacks_if_terminated: true
        other = -> { 1 }; again = -> { 2 }
      end
    RUBY
    digest = Sigfactory::Bodies.lambda_at(text, 3) or flunk("no digest")
    assert_equal digest, Sigfactory::Bodies.lambda_at("#{text}\n# a comment", 3)
    refute_equal digest, Sigfactory::Bodies.lambda_at(text.sub("halted?", "stopped?"), 3)
    assert_nil Sigfactory::Bodies.lambda_at(text, 2)
    assert_nil Sigfactory::Bodies.lambda_at(text, 5)
  end
end

# frozen_string_literal: true

require "test_helper"
require "sigfactory/bodies"
require "hegel"

# Whatever the layout of a text, the digests of its methods are the ones
# of the text as it was written: blank lines, comments, and indentation
# are not part of a body.
class BodiesPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 100, seed: 7 }.freeze

  LINES = [
    "module Paper", "class Sheet", "def fold(times, rate = 0.5)", "halves = size / 2",
    "times.times { crease(halves * rate) }", "return self if halves > 10 # cap", "\"done: \#{halves}\"", "end",
    "def self.blank = new", "end", "end"
  ].freeze

  def digests(source) = Sigfactory::Bodies.of(source).to_h { [_1.key, _1.digest] }

  def test_layout_never_changes_a_digest
    plain = digests(LINES.join("\n"))
    assert_equal ["Paper::Sheet#fold@0", "Paper::Sheet.blank@0"], plain.keys
    Hegel.test(**SETTINGS) do |tc|
      noisy = LINES.map do |line|
        note = tc.draw(sampled_from(["", "# why\n", "\n", "=begin\nold\n=end\n"]))
        "#{note}#{' ' * tc.draw(integers(min_value: 0, max_value: 6))}#{line}"
      end
      assert_equal plain, digests(noisy.join("\n"))
    end
  end

  # Each line of a method answers with that method, and a marker scoped to
  # the method is found on the line it was taken from.
  def test_a_line_of_a_method_is_found_in_that_method
    source = LINES.join("\n")
    fold = Sigfactory::Bodies.of(source).first
    Hegel.test(**SETTINGS) do |tc|
      line = tc.draw(integers(min_value: fold.first, max_value: fold.last))
      assert_equal fold.key, Sigfactory::Bodies.around(source, line).key
      text = LINES.fetch(line - 1)
      assert_equal line - 1, Sigfactory::Bodies.find(source, "Paper::Sheet#fold: #{text}")
    end
  end
end

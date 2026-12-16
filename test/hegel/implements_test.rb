# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/implements"

# A text drawn from the blocks Implements notes and the ones it leaves:
# whatever it adds is comments, so every token but a line end keeps its kind,
# its text, its line, and its column, and every line keeps what it had.
class ImplementsPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  SETTINGS = { test_cases: 200, seed: 7 }.freeze

  PIECES = [
    "class_methods do\n  def count_all(x = 1)\n    where(x).count\n  end\nend\n",
    "define_method :label do\n  total\nend\n",
    "class_methods do\n  def short = 1\nend\n",
    "class_methods do # said already\n  def long\n  end\nend\n",
    "Point = Data.define(:x) do |klass|\n  def sum = x\nend\n",
    "Size = Struct.new(:w) do\n  def double\n    w * 2\n  end\nend\n",
    "Empty = Class.new do\nend\n",
    "Inline = Data.define(:a) { def b = a }\n",
    "items.each do |item|\n  def nothing; end\nend\n",
    "def plain(a)\n  a\nend\n"
  ].freeze

  def draw_text(tc, test)
    body = Array.new(tc.draw(test.integers(min_value: 1, max_value: 5))) { tc.draw(test.sampled_from(PIECES)) }.join
    nested = body.lines.map { "  #{_1}" }.join
    "module Shop\n#{nested}end\n"
  end

  def tokens(text) = Prism.lex(text).value.map(&:first).reject { %i[COMMENT NEWLINE IGNORED_NEWLINE].include?(_1.type) }.map { [_1.type, _1.value, _1.location.start_line, _1.location.start_column] }

  def test_what_implements_adds_moves_nothing
    Hegel.test(**SETTINGS) do |tc|
      text = draw_text(tc, self)
      known = tc.draw(booleans)
      noted = Sigfactory::Implements.annotate(text, ->(_) { known }, ->(_) { "Order" }, ->(_) { "::Order" }, "app/models/order.rb")
      assert_equal text.lines.size, noted.lines.size, text
      text.lines.zip(noted.lines).each { |before, after| assert after.start_with?(before.chomp), text }
      assert Prism.parse(noted).success?, noted
      assert_equal tokens(text), tokens(noted), noted
    end
  end

  # A note about self is a comment at the end of a line too, on any lines
  # the caller names, and what Implements adds after it moves nothing
  # either.
  def test_a_note_about_self_moves_nothing
    Hegel.test(**SETTINGS) do |tc|
      text = draw_text(tc, self)
      lines = tc.draw(arrays(integers(min_value: 1, max_value: text.lines.size + 2), max_size: 4, unique: true))
      noted = Sigfactory::Implements.noted(text, lines.to_h { [_1, "::Order & ::Order::_Unsaved"] })
      both = Sigfactory::Implements.annotate(noted, ->(_) { true }, ->(_) { "Order" })
      [noted, both].each do |after_text|
        assert_equal text.lines.size, after_text.lines.size, text
        text.lines.zip(after_text.lines).each { |before, after| assert after.start_with?(before.chomp), text }
        # The end of the text is past a note on the last line.
        assert_equal tokens(text)[...-1], tokens(after_text)[...-1], after_text
      end
      assert_equal lines.count { _1 <= text.lines.size }, noted.scan("# @type self: ::Order & ::Order::_Unsaved").size
    end
  end
end

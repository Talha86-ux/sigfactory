# frozen_string_literal: true

# An archive needs all the lines on one path. These shop constants are
# outside a def so this test isolates selection from method review.
require "minitest/autorun"
require "hegel"
require_relative "locked_files"

class LockedAlternativesTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_the_lines_of_a_path_stand_or_fall_together
    lines = ["PRICE = 1", "CART = 2", "ITEM = 3"]
    Hegel.test(test_cases: 30, seed: 7) do |tc|
      mask = tc.draw(integers(min_value: 0, max_value: 7))
      source = lines.select.with_index { |_, i| mask[i] == 1 }.join("\n")
      [[lines.take(1), lines.drop(1)], [lines.drop(1), lines.take(1)]].each do |paths|
        answer = LockedFiles.file_evidence("lib/shop.rb", source, [paths], "shop-1.0")
        assert_equal mask.odd? || mask == 6, !answer.nil?
      end
    end
  end
end

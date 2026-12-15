# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/receivers"

# A chain of classes drawn at random: every class in a chain shares its
# objects with every other, a sibling off the chain's first class shares
# only with that one, and a class no one knows shares with all.
class ReceiversPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_siblings_are_separate_but_every_step_in_a_chain_shares_the_reader
    Hegel.test(test_cases: 100, database: nil) do |tc|
      length = tc.draw(integers(min_value: 1, max_value: 20))
      names = Array.new(length) { |i| "Stamp#{i}" }
      parents = names.each_with_index.to_h { |name, i| [name, i.zero? ? nil : names[i - 1]] }
      parents["Label"] = names.first
      known = Sigfactory::Receivers.hierarchy(parents:, modules: Set.new, mixins: {})
      picked = tc.draw(sampled_from(names))
      assert Sigfactory::Receivers.shared?(known, picked, names.last)
      assert_equal picked == names.first, Sigfactory::Receivers.shared?(known, picked, "Label")
      assert Sigfactory::Receivers.shared?(known, picked, "Unknown")
    end
  end
end

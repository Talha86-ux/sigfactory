# frozen_string_literal: true

require "test_helper"
require "hegel"
require "sigfactory/unchecked"

# Count each lost receiver once, even when unrelated methods share a parameter name.
class RootsPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_rank_is_independent_of_file_order
    Hegel.test(test_cases: 60, seed: 7) do |tc|
      owners = tc.draw(arrays(sampled_from(%w[Parcel#send_box Parcel#wrap Order#wrap]), max_size: 20))
      queries = owners.map do |owner|
        origin = Sigfactory::Origin.new("parameter", "box", owner, [], [])
        Sigfactory::Query.new("shop.rb", 1, 0, "size", "untyped", "box", origin)
      end
      rows = Sigfactory::Unchecked.roots(queries)
      assert_equal owners.tally.values.sort.reverse, rows.map(&:count)
      assert_equal rows, Sigfactory::Unchecked.roots(queries.reverse)
    end
  end
end

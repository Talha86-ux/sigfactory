# frozen_string_literal: true

# A spec group belongs to one file and line. Neither its class nor its
# signature file can be shared with another group that has the same words.
require "test_helper"
require "hegel"
require "sigfactory/specs"

class SpecPathTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_groups_keep_the_separator_in_their_identity
    Hegel.test(test_cases: 16, seed: 21) do |tc|
      item = tc.draw(sampled_from(%w[order coupon parcel receipt]))
      line = tc.draw(sampled_from([1, 2, 10, 30]))
      names = %w[/ _ -].product([line, line + 1]).map do |separator, number|
        Sigfactory::Specs.name("spec/models/gift#{separator}#{item}_spec.rb", number)
      end
      assert_equal names.size, names.uniq.size
      assert_equal names.size, names.map { Sigfactory::Signatures.path_of(_1) }.uniq.size
    end
  end
end

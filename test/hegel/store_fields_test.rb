# frozen_string_literal: true

# A store needs both the method that passes the block and the builder
# that yields. Each field also needs its own constructor evidence.
require "test_helper"
require "sigfactory/contracts"
require "hegel"

class StoreFieldsPropertyTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_only_the_members_with_all_their_bodies_stand
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("activerecord-typedstore/store_fields:") }
    assert_equal 4, contracts.size
    premises = contracts.flat_map(&:premises).uniq
    Hegel.test(test_cases: 40, seed: 3) do |tc|
      bodies = premises.filter_map do |premise|
        answer = tc.draw(sampled_from(%i[missing changed same]))
        next if answer == :missing

        digest = answer == :same ? premise.bodies.first : "other"
        Sigfactory::Facts::Body.new(gem: premise.gem, path: premise.path, key: premise.key, version: "1", state: "active", digest:, detail: nil)
      end
      known = bodies.reject { _1.digest == "other" }.map(&:key)
      Sigfactory::Contracts.standing(contracts, bodies).each do |row|
        method = row.contract.typed.first.name
        needed = method == "typed_store" ? "Extension#typed_store" : "Field#initialize"
        expected = ["DSL#initialize", needed].all? { |part| known.any? { _1.end_with?("::#{part}@0") } }
        assert_equal expected, row.broken.empty?
      end
    end
  end
end

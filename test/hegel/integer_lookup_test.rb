# frozen_string_literal: true

# A string id belongs to a lookup only while the checked conversion
# holds. It says nothing about an assignment or a custom key.
require "test_helper"
require "hegel"
require "sigfactory/contracts"

class IntegerLookupTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_the_lookup_still_returns_the_record
    errors = Probe.check(<<~SOURCE, contracts: Sigfactory::Contracts.shipped).map(&:to_s)
      LineItem.find("1").bad_sku
      LineItem.where(id: "2").find("2").bad_sku
      LineItem.find_by(id: "3")&.bad_sku
      LineItem.find(:wrong)
    SOURCE
    assert_equal 4, errors.size, errors.join("\n")
    assert_equal 3, errors.count { _1.match?(/::LineItem.*bad_sku/) }, errors.join("\n")
    assert_match(/find|Symbol/, errors.last)
  end

  def test_only_a_single_key_on_a_database_lookup_gains_the_string
    errors = Probe.check(<<~SOURCE, contracts: Sigfactory::Contracts.shipped).map(&:to_s)
      LineItem.find(["1"])
      LineItem.find("1", "2")
      LineItem.where(id: ["1"])
      Order.new.line_items.find("1")
      LineItem.new.id = "1"
    SOURCE
    assert_equal [1, 2, 3, 4, 5], errors.map { _1.split(":").fetch(1).to_i }.uniq.sort, errors.join("\n")
  end

  def test_every_step_of_the_conversion_is_needed
    contracts = Sigfactory::Contracts.shipped.select(&:string_ids)
    keys = contracts.fetch(0).premises.map(&:key)
    facts = Shop.facts
    signatures = lambda do |data|
      Sigfactory::Signatures.of(data, Shop.declarations, Shop.outlines, contracts).fetch("line_item.rbs")
    end
    before = signatures.call(facts)
    assert_equal 2, before.scan(/def (?:self\.)?find: \(\(::Integer \| ::String\) id\)/).size
    refute_match(/def id=: .*::String/, before)
    Hegel.test(test_cases: 12, seed: 18) do |tc|
      key = tc.draw(sampled_from(keys))
      bodies = facts.bodies.map { _1.key == key ? _1.with(digest: "0" * 64) : _1 }
      after = signatures.call(facts.with(bodies: bodies))
      assert_equal 3, after.scan(/def (?:self\.)?find: \(::Integer id\)/).size, key
      refute_match(/def (?:self\.)?find_by: \(\?id: [^,]*::String/, after, key)
    end
  end
end

# frozen_string_literal: true

require "test_helper"
require "sigfactory/contracts"

# The finders of a model's relation, its collection, and its own object
# are typed by the contract that stands on their bodies, and the query
# methods sigfactory writes itself do not write them there: where the
# contract does not stand, the finder is untyped, with the reason.
class WithheldFindersTest < Minitest::Test
  FINDERS = Sigfactory::Contracts.shipped.select { _1.name.start_with?("activerecord/record_finders: ") }
  TAKE = "ActiveRecord::FinderMethods#take@0"

  def lines(facts) = Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, FINDERS).fetch("order.rbs").lines.grep(/def (?:self\.)?take:/)

  def test_a_standing_contract_types_take
    assert_equal ["  def self.take: () -> ::Order? | (::Integer) -> ::Array[::Order]\n",
                  "  def take: () -> ::Order? | (::Integer) -> ::Array[::Order]\n",
                  "  def take: () -> ::Order? | (::Integer) -> ::Array[::Order]\n"], lines(Shop.facts)
  end

  def test_another_body_leaves_take_untyped_and_says_why
    changed = Shop.facts.with(bodies: Shop.facts.bodies.map { _1.key == TAKE ? _1.with(digest: "0" * 64) : _1 })
    untyped = "(*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped\n"
    assert_equal ["  def self.take: #{untyped}", "  def take: #{untyped}", "  def take: #{untyped}"], lines(changed)
    reasons = Sigfactory::Signatures.untyped(changed, Shop.declarations, Shop.outlines, FINDERS)
                                    .filter_map { |owner, entry| owner if entry.subject.match?(/\Amethod (?:self\.)?take\z/) }
    assert_equal %w[Order Order::ActiveRecord_Associations_CollectionProxy Order::ActiveRecord_Relation], reasons.select { _1.start_with?("Order") }.sort
  end

  # Without the contract, the registry writes the finders as before.
  def test_with_no_contract_the_registry_types_take
    text = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, []).fetch("order.rbs")
    assert_includes text, "  def take: () -> ::Order?\n          | (::Integer) -> ::Array[::Order]\n"
  end
end

# frozen_string_literal: true

# A relation delegates each to its records. A collection reads its own
# target, so the proof for the relation cannot type the collection.
require "test_helper"
require "hegel"
require "sigfactory/contracts"

class RelationIterationTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_each_yields_the_model_and_returns_its_records
    ruby = <<~RUBY
      Order.where(status: "paid").each { |order| order.totl }
      Order.where(status: "paid").each.first.totl
      Order.where(status: "paid").each { |order| order.total }.first.totl
    RUBY
    errors = Probe.check(ruby, contracts: Sigfactory::Contracts.shipped).map(&:to_s)
    assert_equal 3, errors.size, errors.join("\n")
    errors.each { |error| assert_match(/::Order.*totl/, error) }
  end

  def test_each_needs_the_relation_to_load_its_own_records
    models = Shop.facts.models.map(&:name)
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("activerecord/relation_iteration: ") }
    bodies = Shop.facts.bodies.map { |b| b.key == "ActiveRecord::Relation#load@0" ? b.with(digest: "0" * 64) : b }
    changed = Shop.facts.with(bodies: bodies)
    outputs = [Shop.facts, changed].map { Sigfactory::Signatures.of(_1, Shop.declarations, Shop.outlines, contracts) }
    Hegel.test(test_cases: 16, seed: 64) do |tc|
      model = tc.draw(sampled_from(models))
      original, withheld = outputs.map { _1.fetch(Sigfactory::Signatures.path_of(model)) }
      type = "def each: () { (::#{model}) -> void }"
      assert_equal 1, original.scan(type).size
      assert_includes original.split("class ::#{model}::ActiveRecord_Relation ").last.split("\nend").first, type
      refute_includes withheld, type
      assert_includes withheld, "def each: (*untyped"
    end
  end
end

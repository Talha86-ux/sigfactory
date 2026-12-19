# frozen_string_literal: true

# Relations and collections read different records. A change in one
# loading path must leave the proof for the other path intact.
require "test_helper"
require "hegel"
require "sigfactory/contracts"

class RelationIterationTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_each_yields_the_model_and_returns_its_records
    # A query from the class may run under an association's scoping and
    # give its association relation, so the relation is named here.
    ruby = <<~RUBY
      paid = Order.where(status: "paid") #: Order::ActiveRecord_Relation
      paid.each { |order| order.totl }
      Customer.new.orders.each { |order| order.totl }
      Customer.new.orders.each.first.totl
      paid.each.first.totl
      paid.each { |order| order.total }.first.totl
    RUBY
    errors = Probe.check(ruby, contracts: Sigfactory::Contracts.shipped).map(&:to_s)
    assert_equal 5, errors.size, errors.join("\n")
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
      assert_equal 3, original.scan(type).size
      assert_includes original.split("class ::#{model}::ActiveRecord_Relation ").last.split("\nend").first, type
      assert_equal 1, withheld.scan(type).size
      assert_includes withheld.split("class ::#{model}::ActiveRecord_Associations_CollectionProxy ").last.split("\nend").first, type
      assert_includes withheld, "def each: (*untyped"
    end
  end

  def test_each_loses_only_the_collection_type_when_its_loader_changes
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("activerecord/relation_iteration: ") }
    %w[CollectionProxy#records CollectionProxy#load_target CollectionAssociation#load_target].each do |method|
      key = "ActiveRecord::Associations::#{method}@0"
      bodies = Shop.facts.bodies.map { |b| b.key == key ? b.with(digest: "0" * 64) : b }
      files = Sigfactory::Signatures.of(Shop.facts.with(bodies: bodies), Shop.declarations, Shop.outlines, contracts)
      Shop.facts.models.each do |model|
        text = files.fetch(Sigfactory::Signatures.path_of(model.name))
        type = "def each: () { (::#{model.name}) -> void }"
        # The relation and the association relation load their own records.
        assert_equal 2, text.scan(type).size, key
        assert_includes text.split("class ::#{model.name}::ActiveRecord_Relation ").fetch(1).split("\nend").first, type
      end
    end
  end
end

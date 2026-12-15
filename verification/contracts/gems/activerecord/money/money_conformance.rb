# frozen_string_literal: true

# Runs the application's money codec (app/models/money.rb) on the
# bundle's own Active Record, on tables of its own in memory. It sees
# that the codec reads an integer column as a Money and takes a Money or
# a number, that sum over rows and over no rows is a Money, that a none
# relation sums to the Integer 0, and that a minimum or maximum over no
# rows is nil. It hands the contract what it saw and the digest of the
# codec it ran, which the contract compares with the application's own
# file. It runs in the bundle that the conformances share, whose
# application defines the codec.

require_relative "../../../conformance"

Contracts::Conformance.run("money", database: :memory, plan: :required) do |check|
  check.table(:sigfactory_money_baskets)
  check.table(:sigfactory_money_prices) do |t|
    t.integer :basket_id, null: false
    t.integer :amount
  end
  # The association finds its class by name, so the classes are constants.
  space = Object.const_set(:SigfactoryMoney, Module.new)
  basket_class = space.const_set(:Basket, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_money_baskets"
    has_many :prices, class_name: "SigfactoryMoney::Price", foreign_key: :basket_id
  end)
  price_class = space.const_set(:Price, Class.new(ActiveRecord::Base) do
    self.table_name = "sigfactory_money_prices"
    attribute :amount, Money::Type.new
    belongs_to :basket, class_name: "SigfactoryMoney::Basket"
  end)
  shown = lambda do |value|
    case value
    when Money then { kind: "money", cents: value.cents }
    when Integer then { kind: "integer", value: }
    when NilClass then { kind: "nil" }
    else raise "Unexpected money result #{value.class}"
    end
  end

  basket = basket_class.create!
  empty = basket_class.create!
  first = basket.prices.create!(amount: Money.new(19))
  basket.prices.create!(amount: 23)
  basket.prices.create!(amount: nil)
  codec = price_class.type_for_attribute("amount")
  check.holds("the codec casts a Money or a number, refuses a string, and writes the cents") do
    codec.cast("19").nil? && codec.cast(19) == Money.new(19) && codec.serialize(first.reload.amount) == 19 && codec.deserialize(nil).nil?
  end
  values = check.observing do
    {
      read: first.amount, addition: first.amount + Money.new(23), sum: basket.prices.sum(:amount),
      empty_sql_sum: empty.prices.sum(:amount), contradiction_sum: price_class.where(id: []).sum(:amount),
      null_relation_sum: price_class.none.sum(:amount), null_relation_maximum: price_class.none.maximum(:amount),
      maximum: basket.prices.maximum(:amount), minimum: basket.prices.minimum(:amount),
      empty_sql_minimum: empty.prices.minimum(:amount), missing_value: basket.prices.where(amount: nil).pluck(:amount).first
    }
  end
  check.holds("a sum and an extreme give a Money, a sum of no rows is a Money of 0, and a none relation sums to 0") do
    values.values == [Money.new(19), Money.new(42), Money.new(42), Money.new(0), Money.new(0), 0, nil,
      Money.new(23), Money.new(19), nil, nil]
  end

  source = Money.instance_method(:initialize).source_location.first
  check.saw(**values.transform_values(&shown), codec: Digest::SHA256.file(source).hexdigest)
end

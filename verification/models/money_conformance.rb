# frozen_string_literal: true

require "digest"
require "json"
require_relative "../../test/fixture/shop/config/environment"

module MoneyConformance
  class Basket < ActiveRecord::Base
    self.table_name = "conformance_money_baskets"
    has_many :prices, class_name: "MoneyConformance::Price", foreign_key: :basket_id
  end

  class Price < ActiveRecord::Base
    self.table_name = "conformance_money_prices"
    attribute :amount, Money::Type.new
    belongs_to :basket, class_name: "MoneyConformance::Basket"
  end

  def self.result(value)
    case value
    when Money then { kind: "money", cents: value.cents }
    when Integer then { kind: "integer", value: }
    when NilClass then { kind: "nil" }
    else raise "Unexpected money result #{value.class}"
    end
  end

  def self.run
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define do
      create_table :conformance_money_baskets
      create_table :conformance_money_prices do |table|
        table.integer :basket_id, null: false
        table.integer :amount
      end
    end
    basket = Basket.create!
    empty = Basket.create!
    first = basket.prices.create!(amount: Money.new(19))
    basket.prices.create!(amount: 23)
    basket.prices.create!(amount: nil)
    codec = Price.type_for_attribute("amount")
    raise "Unexpected money conversion" unless codec.cast("19").nil? && codec.cast(19) == Money.new(19) &&
      codec.serialize(first.reload.amount) == 19 && codec.deserialize(nil).nil?
    values = {
      read: first.amount, addition: first.amount + Money.new(23), sum: basket.prices.sum(:amount),
      empty_sql_sum: empty.prices.sum(:amount), contradiction_sum: Price.where(id: []).sum(:amount),
      null_relation_sum: Price.none.sum(:amount), null_relation_maximum: Price.none.maximum(:amount),
      maximum: basket.prices.maximum(:amount), minimum: basket.prices.minimum(:amount),
      empty_sql_minimum: empty.prices.minimum(:amount), missing_value: basket.prices.where(amount: nil).pluck(:amount).first
    }
    expected = [Money.new(19), Money.new(42), Money.new(42), Money.new(0), Money.new(0), 0, nil,
      Money.new(23), Money.new(19), nil, nil]
    raise "Unexpected money aggregate" unless values.values == expected
    values.transform_values { result(_1) }
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  if plan["unresolved"]
    puts JSON.pretty_generate(plan)
  else
    path = Money.instance_method(:initialize).source_location.first
    matched = Digest::SHA256.file(path).hexdigest == plan.fetch("codec") && plan.fetch("sources").all? do |file, row|
      gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
      gem && Digest::SHA256.file(File.join(gem.full_gem_path, file)).hexdigest == row.fetch("sha256")
    end
    result = matched ? plan.merge(values: MoneyConformance.run) : { unresolved: "money conformance source mismatch" }
    puts JSON.pretty_generate(result)
  end
end

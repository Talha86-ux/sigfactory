# frozen_string_literal: true

# Observe which ungrouped calculations reach the actual attribute decoder.
# Store scalar witnesses only. The database is rebuilt in memory.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!

def location(method, base)
  file, line = method.source_location
  raise unless file.start_with?("#{base}/")
  { owner: method.owner.name, path: file.delete_prefix("#{base}/"), line:, sha256: Digest::SHA256.file(file).hexdigest }
end

gem = Gem.loaded_specs.fetch("activerecord")
methods = %i[sum calculate execute_simple_calculation type_cast_calculated_value].to_h do |name|
  [name, location(Order.all.method(name), gem.full_gem_path)]
end
type = Order.type_for_attribute("total")
raise unless type.instance_of?(Money::Type) && Order.columns_hash.fetch("total").type == :integer
conversions = %i[type cast serialize deserialize].to_h { [_1, location(type.method(_1), Rails.root.to_s)] }
odd = Money.new("17")
raise unless type.cast(odd).equal?(odd) && type.serialize(odd) == "17"
raise unless type.deserialize("17").cents == 17 && type.deserialize(nil).nil? && type.cast("17").nil?
raise unless Order.new(total: odd).total.cents == "17"

def sample(name, expected, decoded)
  inputs = []
  trace = TracePoint.new(:call) do |event|
    next unless event.method_id == :deserialize && event.defined_class == Money::Type
    inputs << event.binding.local_variable_get(:value)
  end
  value = trace.enable(target_thread: Thread.current) { yield }
  raise "#{name} decoder mismatch" unless inputs == decoded
  if expected.nil?
    raise unless value.instance_of?(Integer) && value.zero?
  else
    raise unless value.instance_of?(Money) && value.cents.instance_of?(Integer) && value.cents == expected
  end
  { name:, inputs:, result: value.class.name, payload: expected || value }
end

owner = Customer.create!(name: "sum")
coupon = Coupon.create!(code: "sum", percent: 1)
fresh = Coupon.new
samples = []
samples << sample("new owner", nil, []) { fresh.orders.paid_total }
samples << sample("saved empty", 0, [0]) { coupon.orders.paid_total }
samples << sample("explicit none", nil, []) { Order.none.where(status: :paid).sum(:total) }
samples << sample("no matches", 0, [0]) { Order.where(id: []).sum(:total) }
samples << sample("empty predicate", 0, [0]) { Order.where("1=0").sum(:total) }
begin
  fresh.orders.paid_total.cents
  raise "Expected a missing reader"
rescue NoMethodError => error
  raise unless error.name == :cents && error.receiver == 0
end
[21, -4].each { |n| Order.create!(customer: owner, coupon:, status: :paid, total: Money.new(n)) }
Order.create!(customer: owner, coupon:, status: :pending, total: Money.new(90))
samples << sample("paid only", 17, [17]) { coupon.orders.paid_total }
coupon.orders.load
coupon.orders.build(total: Money.new(500), status: :paid)
samples << sample("loaded with unsaved item", 17, [17]) { coupon.orders.paid_total }
raise unless Order.group(:status).sum(:total) == { "paid" => Money.new(17), "pending" => Money.new(90) }
raise unless Order.none.group(:status).sum(:total) == {}
puts JSON.pretty_generate({ gem: gem.full_name, methods:, conversions:, samples:,
                            grouped: "Hash", dirty_payload: "String", failed_reader: "Integer#cents" })

# frozen_string_literal: true

# Readers of one Order across build, assignment, a refused save, a
# successful save, reload, and destroy. The shop bundle runs it:
#   DATABASE_URL=sqlite3::memory: bundle exec ruby ../../../verification/models/record_state_conformance.rb
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "rbs"
require "rbs/test"

ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")

customer = Customer.create!(name: "Sample")
built = Order.new
raise "A new order already has an id" unless !built.persisted? && built.id.nil? && built.customer_id.nil? &&
  built.customer.nil? && built.status == "pending"

built.customer = customer
built.total = Money.new(100)
raise "Assignment stored an id" unless !built.persisted? && built.id.nil? && built.customer_id && built.status == "pending"

before = Order.count
blank = Order.new
raise "A save without a customer wrote a row" unless blank.save == false && blank.id.nil? && Order.count == before &&
  blank.errors.full_messages == ["Customer must exist"]

saved = Order.create!(customer:, total: Money.new(100))
raise "A saved order has no id" unless saved.persisted? && saved.id.is_a?(Order::Id) && saved.customer_id.is_a?(Customer::Id) &&
  saved.status == "pending"
saved.reload
raise "Reload dropped the id" unless saved.persisted? && saved.id.is_a?(Order::Id)
saved.destroy
raise "Destroy dropped the id" unless !saved.persisted? && saved.destroyed? && saved.id.is_a?(Order::Id)

begin
  Order.insert_all!([{ total: 1, status: "pending", customer_id: nil, created_at: Time.now, updated_at: Time.now }])
  raise "The database accepted a null customer_id"
rescue ActiveRecord::NotNullViolation
end

checker = RBS::Test::TypeCheck.new(self_class: Order, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
  sample_size: 1, unchecked_classes: [])
strict = RBS::Parser.parse_type("::Order::Id")
loose = RBS::Parser.parse_type("::Order::Id?")
raise "Nil was accepted as Order::Id" if checker.value(nil, strict)
raise "Nil was refused as Order::Id?" unless checker.value(nil, loose)
raise "A saved id was refused as Order::Id" unless checker.value(saved.id, strict)

puts "record state ok"

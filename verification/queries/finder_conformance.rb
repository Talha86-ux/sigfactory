# frozen_string_literal: true

# Use the controlled shop only. Reproduce empty and successful outcomes
# for a model and an association under the real Rails implementation.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!
customer = Customer.create!(name: "Finder", email: " FINDER@example.org ")
raise unless customer.email == "finder@example.org" && Customer.find_by!(email: "  Finder@example.org") == customer
order = Order.create!(customer:, total: Money.new(12))
[Order, customer.orders].each do |query|
  raise unless query.find_by(note: "absent").nil?
  begin
    query.find_by!(note: "absent")
    raise "Missing record returned normally"
  rescue ActiveRecord::RecordNotFound
    # The bang method's empty case cannot return a nil receiver.
  end
  raise unless query.find_by(note: nil) == order && query.find_by!(note: nil) == order
end
raise unless order.reload.equal?(order)
raise unless customer.orders.select { true } == [order] && customer.orders.reject { true } == []
puts "Checked two finder paths, reload identity and collection filters."

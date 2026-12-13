# frozen_string_literal: true

# Collect direct model capabilities without using the application's
# declarations. Exercise real consumers in isolation, including orphans.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require_relative "../../test/fixture/shop/test/support/receipt_printer"

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!
models = ApplicationRecord.descendants.reject(&:abstract_class?).sort_by(&:name)
inventory = models.to_h do |model|
  model.define_attribute_methods if model.table_exists?
  [model.name, { table: model.table_exists?, methods: model.public_instance_methods.map(&:to_s).sort,
                 associations: model.reflect_on_all_associations.to_h { [_1.name, _1.polymorphic? ? nil : _1.class_name] } }]
end
sources = [Restock, Checkout, ReceiptPrinter].to_h do |klass|
  methods = klass.public_instance_methods(false)
  methods << :initialize if klass.private_instance_methods(false).include?(:initialize)
  files = methods.map { klass.instance_method(_1).source_location.first }.uniq
  raise unless files.one? && files.first.start_with?("#{Rails.root}/")
  [klass.name, { path: files.first.delete_prefix("#{Rails.root}/"), sha256: Digest::SHA256.file(files.first).hexdigest }]
end
customer = Customer.create!(name: "Alice", email: "alice@example.org")
coupon = Coupon.create!(code: "shop", percent: 5)
checkout = Checkout.new(customer)
raise unless checkout.largest.nil? && checkout.skus == []
order = checkout.place("abc", 1, Money.new(23))
raise unless order.persisted? && order.placed_at && order.total == Money.new(23)
raise unless checkout.largest == Money.new(23) && checkout.skus == ["abc"]
raise unless checkout.recent.to_a == []
printer = ReceiptPrinter.new
raise unless printer.lines(order) == ["abc", "23"] && printer.heading(customer) == "alice@example.org: 0 paid"
raise unless printer.latest(order) == ["abc"]
raise unless Restock.new(customer).sold_out == []
order.update!(status: :shipped, coupon:)
raise unless checkout.recent.to_a == [order]
examples = [customer, coupon, GiftCoupon.new].map do |host|
  relation = Restock.new(host).shipped
  raise unless relation.model == Order && relation.to_a == (host.persisted? ? [order] : [])
  host.class.name
end
items = [order, customer].map do |host|
  raise unless Restock.new(customer).skus(host) == ["abc"]
  host.class.name
end
order.line_items.load
order.line_items.build
raise unless Restock.new(customer).skus(order) == ["abc", nil]
begin
  Checkout.new(coupon).place("abc", 1, Money.new(23))
  raise "Coupon unexpectedly created an order without a customer"
rescue ActiveRecord::RecordInvalid => e
  raise unless e.record.is_a?(Order) && e.record.errors.include?(:customer)
  rejected = { candidate: coupon.class.name, error: e.class.name, association: "customer" }
end
before = Order.joins(:customer).find(order.id)
customer.delete
begin
  printer.latest(before)
  raise "Expected an orphan failure"
rescue NoMethodError => e
  raise unless e.receiver.nil? && e.name == :last_order
  failure = { method: e.name, receiver: e.receiver.class.name, line: e.backtrace_locations.first.lineno }
end
fallback = before.customer&.last_order || before
raise unless fallback.equal?(before) && fallback.line_items.pluck(:sku) == ["abc"]
puts JSON.generate({ rejected:, fallback: true, inventory:, sources:, examples:, items:, failure:, schema: Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest })

# frozen_string_literal: true

# Collect a bounded query contract from live shop records. Only exercise
# known fixture scenarios. Never invoke arbitrary scopes during discovery.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!

models = ApplicationRecord.descendants.sort_by(&:name)
inventory = models.to_h do |model|
  next [model.name, { unresolved: "no table" }] unless model.table_exists?

  model.define_attribute_methods
  attributes = model.attribute_types.to_h do |name, type|
    [name, { type: type.class.name, null: model.columns_hash[name]&.null,
             owner: model.instance_method(name).owner.name }]
  end
  associations = model.reflect_on_all_associations.to_h do |a|
    [a.name, { macro: a.macro, target: a.polymorphic? ? nil : a.klass.name,
               owner: model.instance_method(a.name).owner.name }]
  end
  [model.name, { table: model.table_name, attributes:, associations: }]
end

# Check a nonempty SQL result. An empty pluck cannot distinguish any two
# element types. Also exercise a cached association after a fresh query.
customer = Customer.create!(name: "Test", email: "Sample@example.com")
order = Order.create!(customer:, placed_at: Time.now)
items = order.line_items
items.create!(sku: "sample", unit_price: Money.new(42))
found = Customer.find_by!(email: "sample@example.com")
raise unless found == customer && found.id.instance_of?(Customer::Id) && found.id.value.is_a?(Integer)
raise unless Customer::Id.superclass == TypedId && Customer.new.id.nil?
raise unless Order.type_for_attribute("customer_id").id_class == Customer::Id
raise unless Order.placed.where(customer_id: found.id).count == 1
raise unless Order.placed.where(customer_id: nil).count.zero?
raise unless Order.new.customer.nil? && order.reload.customer == found
raise unless Customer.new.name.nil? && found.name.instance_of?(String)
raise unless Order.where(status: "pending").first!.line_items.pluck(:sku) == ["sample"]
raise unless items.load.pluck(:sku) == ["sample"]
raise unless LineItem.columns_hash.fetch("sku").null == false
# A proxy can include an unsaved item even with a NOT NULL column.
items.build
raise unless items.pluck(:sku) == ["sample", nil]

mapping = Order.defined_enums.fetch("status")
raise unless mapping.keys.all? { _1.match?(/\A[a-z_]+\z/) } && mapping.values.all?(String)
raise unless mapping.values.uniq.size == mapping.size
raise if Order.columns_hash.fetch("status").null
mapping.each_key do |label|
  [label, label.to_sym].each do |value|
    order.update!(status: value)
    raise unless order.reload.status == label && Order.pluck(:status) == [label]
    raise unless Order.where(status: value).first! == order
  end
end
recent = Order.where(customer: found, status: %w[paid shipped]).order(placed_at: :desc).includes(:line_items)
raise unless recent.first! == order && recent.count == 1
raise unless found.order_ids == [order.id] && order.id.instance_of?(Order::Id)
raise unless Order::Id.superclass == TypedId && order.id.value.instance_of?(Integer)
raise unless LineItem.type_for_attribute("order_id").id_class == Order::Id
by_order = LineItem.where(order_id: found.order_ids)
raise unless by_order.pluck(:sku) == ["sample"] && LineItem.where(quantity: 1).pluck(:sku) == ["sample"]
order.status = nil
raise unless order.status.nil?
begin
  order.status = :unknown
  raise "invalid enum accepted"
rescue ArgumentError
  # Assignment checks membership. A raw database write bypasses that check.
end
Order.connection.execute("UPDATE orders SET status = 'unknown'")
raise unless order.reload.status.nil? && Order.pluck(:status) == [nil]
raise unless Order.where(status: :unknown).count == 1

class DuplicateCode < ApplicationRecord
  self.table_name = "orders"
  enum :status, { a: "same", b: "same" }
end
duplicate = DuplicateCode.first!
duplicate.status = :b
raise unless duplicate.status == "b"
duplicate.save!
raise unless duplicate.reload.status == "a"

labels = mapping.keys.map(&:inspect)
writes = labels + mapping.keys.map { _1.to_sym.inspect }
read = "(#{labels.join(' | ')})?"
# Each method references its live implementation, even for delegation
# through an anonymous scope extension or an association proxy.
entries = []
def record(entries, receiver, owner, name, signature, basis)
  method = receiver.public_method(name)
  path, line = method.source_location
  entries << { owner:, name:, signature:, basis:, singleton: receiver.is_a?(Class),
               implementation: method.owner.name || method.owner.to_s,
               source: path&.delete_prefix(Rails.root.to_s + "/")&.sub(%r{.*/gems/}, ""), line: }
end

record(entries, found, "Customer", :name, "() -> ::String?", "name string cast, unsaved nil")
record(entries, found, "Customer", :id, "() -> ::Customer::Id?", "TypedId database decode, unsaved nil")
record(entries, Customer, "Customer", :find_by!, "(email: ::String) -> ::Customer", "normalized email lookup")
record(entries, order, "Order", :customer, "() -> ::Customer?", "belongs_to target or missing")
record(entries, order, "Order", :line_items, "() -> ::LineItem::_Items", "has_many proxy")
record(entries, order, "Order", :status, "() -> #{read}", "enum reverse lookup")
record(entries, Order, "Order", :pluck, "(:status) -> ::Array[#{read}]", "SQL enum decode")
record(entries, Order, "Order", :where, "(status: #{writes.join(' | ')}) -> ::Order::_Filtered", "registered labels only")
record(entries, Order, "Order", :where, "(customer: ::Customer, status: ::Array[#{labels.join(' | ')}]) -> ::Order::_Filtered", "association and label array")
record(entries, recent, "Order::_Filtered", :order, "(placed_at: :desc) -> ::Order::_Filtered", "timestamp ordering")
record(entries, recent, "Order::_Filtered", :includes, "(:line_items) -> ::Order::_Filtered", "association preload")
record(entries, found, "Customer", :order_ids, "() -> ::Array[::Order::Id?]", "orders with possibly unsaved targets")
record(entries, LineItem, "LineItem", :where, "(order_id: ::Array[::Order::Id?]) -> ::LineItem::_SQL", "typed foreign key array")
record(entries, LineItem, "LineItem", :where, "(quantity: ::Integer) -> ::LineItem::_SQL", "integer predicate")
record(entries, by_order, "LineItem::_SQL", :pluck, "(:sku) -> ::Array[::String]", "fresh SQL relation and NOT NULL string")
record(entries, Order, "Order", :placed, "() -> ::Order::_Placed", "placed scope")
record(entries, Order.placed, "Order::_Placed", :where, "(customer_id: ::Customer::Id?) -> ::Order::_Filtered", "foreign key cast")
filtered = Order.where(status: mapping.keys.first)
record(entries, filtered, "Order::_Filtered", :first!, "() -> ::Order", "ungrouped model relation")
record(entries, filtered, "Order::_Filtered", :count, "() -> ::Integer", "ungrouped row count")
record(entries, items, "LineItem::_Items", :pluck, "(:sku) -> ::Array[::String?]", "SQL or loaded target including new records")

classes = [ActiveRecord::Base, ApplicationRecord, Customer, Order, LineItem]
headers = classes.to_h { [_1.name, "class ::#{_1.name} < ::#{_1.superclass.name}"] }
headers["Order::Id"] = "class ::Order::Id < ::TypedId[::Integer]"
headers["Customer::Id"] = "class ::Customer::Id < ::TypedId[::Integer]"
entries.each do |e|
  owner = e.fetch(:owner)
  headers[owner] ||= "interface ::#{owner}"
end
rbs = headers.map do |owner, header|
  methods = entries.select { _1[:owner] == owner }.group_by { [_1[:singleton], _1[:name]] }
  lines = methods.map do |(singleton, name), overloads|
    "  def #{'self.' if singleton}#{name}: #{overloads.map { _1[:signature] }.join("\n    | ")}"
  end
  [header, *lines, "end\n"].join("\n")
end.join("\n")
raise if rbs.include?("untyped")
output = ARGV.fetch(0)
File.write(File.join(output, "models.rbs"), rbs)
paths = %w[Gemfile.lock db/schema.rb] + Dir.glob("app/models/**/*.rb", base: Rails.root).sort
report = { files: paths.to_h { [_1, Digest::SHA256.file(Rails.root.join(_1)).hexdigest] },
           inventory:, headers:, entries:, mapping:, rbs_sha256: Digest::SHA256.hexdigest(rbs),
           assumptions: ["Unchanged shop definitions and casts", "Database ids have integer payloads",
                         "Only the exercised query shapes, no grouping or custom projections"],
           counterexamples: { unmapped: ["unknown", nil], duplicate: ["b", "a"], loaded_proxy: ["sample", nil] } }
File.write(File.join(output, "models.json"), JSON.pretty_generate(report))
puts "Replayed #{entries.size} model contracts and three counterexamples."

# frozen_string_literal: true

# Contrast a qualified projection at SQL time with a later belongs_to
# read. Every destructive example runs in an isolated in-memory database.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"

root = ARGV.fetch(0)
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!
queries = JSON.parse(File.read("#{root}/query_conformance.json"))
schema = Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest
raise unless schema == queries.fetch("schema_sha256")

def tag(value)
  case value
  when TypedId
    raise unless value.value.instance_of?(Integer)
    value.class.name
  when Integer, String, nil then value.class.name
  else raise "Unknown projection type"
  end
end

def column(model, name)
  col = model.columns_hash.fetch(name)
  type = model.type_for_attribute(name)
  { name: "#{model.table_name}.#{name}", nullable: col.null, sql: col.type, decoder: type.class.name,
    key: (type.id_class.name if type.instance_of?(TypedId::Type)) }
end

c = Customer.create!(name: "Alice")
other = Customer.create!(name: "Bob", email: "bob@example.org")
coupon = Coupon.create!(code: "save", percent: 10)
matched = Order.create!(customer: c, coupon:, total: Money.new(10))
Order.create!(customer: other, coupon:, total: Money.new(20))
orphan = Customer.create!(name: "Gone")
Order.create!(customer: orphan, total: Money.new(30))
orphan.delete
base_id = column(Order, "id")
rows = []
Order.reflect_on_all_associations(:belongs_to).each do |reflection|
  raise if reflection.scope || reflection.polymorphic?
  model = reflection.klass
  names = { Customer => %w[id name email], Coupon => %w[id code percent] }.fetch(model)
  columns = names.map { column(model, _1) }
  calls = columns.map { [_1] } + [[base_id, columns.first], columns.first(2)]
  %w[joins left_joins left_outer_joins].each do |method|
    origin = queries.fetch("rows").find { _1["via"] == "all" && _1["key"].last == method }
    raise unless origin.fetch("samples").any? { _1.fetch("symbol") == reflection.name.to_s }
    relation = Order.public_send(method, reflection.name).order(:id)
    raise unless relation.to_sql.include?(method == "joins" ? "INNER JOIN" : "LEFT OUTER JOIN")
    probes = calls.map do |fields|
      args = fields.map { _1.fetch(:name) }
      values = relation.pluck(*args)
      loaded = relation.spawn.load
      raise unless loaded.loaded? && loaded.pluck(*args) == values
      raise unless values.size == (method == "joins" ? 2 : 3)
      tags = values.map { |v| (fields.one? ? [v] : v).map { tag(_1) } }
      { fields:, tags: }
    end
    rows << { method:, association: reflection.name, target: model.name, source: origin.fetch("target"),
              sql: relation.to_sql, probes: }
  end
end

# Read separate copies so loading one association cannot prime the next.
cases = []
%w[joins left_joins left_outer_joins].each do |method|
  %w[cold warm preloaded reset].each do |mode|
    customer = Customer.create!(name: "Transient")
    order = Order.create!(customer:, total: Money.new(100))
    relation = Order.public_send(method, :customer).where(id: order.id)
    relation = relation.preload(:customer) if mode == "preloaded"
    record = relation.first!
    raise unless record.association(:customer).loaded? == (mode == "preloaded")
    raise unless record.customer == customer if %w[warm reset].include?(mode)
    raise unless relation.pluck("customers.name") == ["Transient"]
    customer.delete
    record.association(:customer).reset if mode == "reset"
    cached = record.association(:customer).loaded?
    read = record.customer
    raise unless read.nil? || read == customer
    raise unless record.reload_customer.nil?
    snapshot = relation.pluck("customers.name")
    after = relation.spawn.first
    raise if after && after.customer
    cases << { method:, mode:, cached:, present: !read.nil?, after_row: !after.nil?, after_projection: snapshot }
  end
end
begin
  Order.joins(:customer).select(:status).find(matched.id).customer
  raise "Missing key read succeeded"
rescue ActiveModel::MissingAttributeError => e
  raise unless e.message.include?("customer_id")
end
pluck = Order.all.method(:pluck)
path, line = pluck.source_location
raise unless path.end_with?("/active_record/relation/calculations.rb")
File.write("#{root}/join_trace.json", JSON.pretty_generate({ schema:, rows:, cases:, missing_key: true,
  pluck: { owner: pluck.owner.name, line:, digest: Digest::SHA256.file(path).hexdigest } }))

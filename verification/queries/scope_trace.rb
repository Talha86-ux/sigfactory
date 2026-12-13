# frozen_string_literal: true

# Replay the three deferred declarations only on the shop's known data.
# Keep definition time, lambda invocation and proxy dispatch separate.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
pending = JSON.parse(File.read(ARGV.fetch(0))).fetch("rows").select { _1["unresolved"] }
raise unless pending.size == 3
sites = pending.to_h do |r|
  path = Rails.root.join(r["site"]).to_s
  raise unless Digest::SHA256.file(path).hexdigest == r["site_digest"]
  [[path, r["at"]], r]
end
events = []
definition = nil
trace = TracePoint.new(:b_call, :b_return, :call, :return) do |t|
  next unless t.path.start_with?("#{Rails.root}/app/models/")
  if t.event == :b_call && (row = sites[[t.path, t.lineno]])
    if row["block"]
      raise unless t.self.instance_of?(Module)
      definition = t.self
    else
      raise unless ActiveRecord::Relation === t.self
      events << { phase: "scope", at: t.lineno, receiver: t.self.class.name, model: t.self.model.name }
    end
  elsif t.event == :b_return && sites.key?([t.path, t.lineno]) && ActiveRecord::Relation === t.self
    raise unless ActiveRecord::Relation === t.return_value && t.return_value.model == t.self.model
    events << { phase: "result", at: t.lineno, model: t.return_value.model.name }
  elsif t.method_id == :paid_total && t.event == :call
    raise unless t.defined_class.equal?(definition) && ActiveRecord::Associations::CollectionProxy === t.self
    events << { phase: "dispatch", receiver: t.self.class.name, model: t.self.model.name, owner: definition.name }
  end
end
report = trace.enable(target_thread: Thread.current) do
  Rails.application.eager_load!
  raise unless definition.equal?(Coupon::OrdersAssociationExtension)
  c = Customer.create!(name: "one")
  other = Customer.create!(name: "other")
  coupon = Coupon.create!(code: "example", percent: 5)
  raise unless c.last_order.nil?
  totals = [coupon.orders.paid_total]
  # Insert in reverse timestamp order. A missing scope must change the result.
  recent = Order.create!(customer: c, coupon:, status: :paid, total: Money.new(20), placed_at: Time.at(20))
  older = Order.create!(customer: c, coupon:, status: :paid, total: Money.new(10), placed_at: Time.at(10))
  Order.create!(customer: other, coupon:, status: :pending, total: Money.new(50), placed_at: Time.at(30))
  Order.create!(customer: other, status: :paid, total: Money.new(90), placed_at: Time.at(40))
  c.reload
  raise unless c.orders.to_a == [older, recent] && c.last_order == recent
  raise unless c.orders.heading == "Orders" && c.orders.method(:heading).owner == OrderListing
  raise if c.orders.respond_to?(:paid_total) || coupon.orders.respond_to?(:heading) || coupon.respond_to?(:paid_total)
  totals << coupon.orders.paid_total
  raise unless totals.all? { _1.instance_of?(Money) && _1.cents.instance_of?(Integer) } && totals.map(&:cents) == [0, 30]
  raise unless Order.columns_hash.fetch("placed_at").type == :datetime && Order.type_for_attribute("total").instance_of?(Money::Type)
  bindings = pending.map do |row|
    reflection = Object.const_get(row["receiver"]).reflect_on_association(row["args"][0]["literal"].delete_prefix(":"))
    raise unless reflection.klass == Order && reflection.macro.to_s == row["name"]
    if row["block"]
      raise unless reflection.extensions.include?(definition)
    else
      %w[scope result].each do |phase|
        raise unless events.any? { _1[:at] == row["at"] && _1[:phase] == phase && _1[:model] == reflection.klass.name }
      end
    end
    { receiver: row["receiver"], site: row["site"], at: row["at"], target: reflection.klass.name,
      macro: reflection.macro, association: reflection.name, columns: reflection.klass.column_names,
      dependent: reflection.options[:dependent], extensions: reflection.extensions.map(&:name) }
  end
  { events:, bindings:, definition: definition.name, cents: totals.map(&:cents), order: ["older", "recent"],
    assumptions: ["Shop money decoder and integer SQL sums", "SQLite adapter", "Unchanged model definitions"] }
end
# Ruby falls back to the original relation for either falsy result.
class FakeOrder
  def order(*) = Order.all
end

class ScopeCustomer < Customer
  has_many :nil_scope, -> { nil }, class_name: "Order", foreign_key: :customer_id
  has_many :false_scope, -> { false }, class_name: "Order", foreign_key: :customer_id
  has_many :fake_scope, -> { FakeOrder.new }, class_name: "Order", foreign_key: :customer_id
  has_many :true_scope, -> { true }, class_name: "Order", foreign_key: :customer_id
  has_many :integer_scope, -> { 42 }, class_name: "Order", foreign_key: :customer_id
  has_many :bad_column, -> { order(:missing) }, class_name: "Order", foreign_key: :customer_id
end
owner = ScopeCustomer.create!(name: "fallback")
only = Order.create!(customer: owner)
raise unless owner.nil_scope.to_a == [only] && owner.false_scope.to_a == [only]
report[:fallbacks] = %w[nil false]
errors = { integer_scope: [NoMethodError, "Integer"], fake_scope: [NoMethodError, "FakeOrder"],
           true_scope: [NoMethodError, "true"], bad_column: [ActiveRecord::StatementInvalid, "missing"] }
report[:failures] = errors.map do |name, (expected, detail)|
  begin
    owner.public_send(name).load
    raise "Expected scope failure"
  rescue expected => e
    raise unless e.message.include?(detail)
    [name, e.class.name]
  end
end.to_h
puts JSON.pretty_generate(report)

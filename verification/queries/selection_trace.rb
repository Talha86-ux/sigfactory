# frozen_string_literal: true

# Observe SQL materialization and missing readers independently of the
# proposed transition table. Use the actual named scope and extension.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"

root = ARGV.fetch(0)
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!
queries = JSON.parse(File.read("#{root}/query_conformance.json"))
raise unless queries.fetch("schema_sha256") == Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest
customer = Customer.create!(name: "Scope")
Order.create!(customer:, total: Money.new(10))
early = Order.create!(customer:, total: Money.new(20), placed_at: Time.utc(2020))
late = Order.create!(customer:, total: Money.new(30), status: :paid, placed_at: Time.utc(2021))
base = Order.placed
raise unless base.count == 2 && base.newest_first.first! == late
raise if Order.new.respond_to?(:newest_first) || Order.all.respond_to?(:newest_first)
extension = base.method(:newest_first)
file, line = extension.source_location
raise unless file == Rails.root.join("app/models/order.rb").to_s && extension.owner.name.nil?
raise unless base.select { _1 == early } == [early]
raise unless Order.columns_hash.fetch("total").null == false && Order.type_for_attribute("total").instance_of?(Money::Type)
raise unless Order.defined_enums.fetch("status").values == %w[pending paid shipped]

def observe(relation, owner)
  raise unless relation.model == Order && relation.method(:newest_first).owner.equal?(owner)
  record = relation.first!
  readers = %i[status total].to_h do |key|
    value = record.public_send(key)
    case key
    when :status
      raise unless %w[pending paid].include?(value)
    when :total
      raise unless value.is_a?(Money) && [20, 30].include?(value.cents)
    end
    [key, true]
  rescue ActiveModel::MissingAttributeError
    [key, false]
  end
  { columns: relation.select_values.map(&:to_s).uniq.sort, readers:, id_missing: record.id.nil? }
end

paths = { full: [], status: [[:select, :status]], total: [[:select, :total]],
          both: [[:select, :status], [:select, :total]] }
ops = [[:select, :status], [:select, :total], [:reselect, :status], [:reselect, :total], [:joins, :customer], [:newest_first]]
rows = paths.flat_map do |state, path|
  relation = path.reduce(base) { |r, call| r.public_send(*call) }
  before = observe(relation, extension.owner)
  ops.map do |op|
    result = relation.public_send(*op)
    after = observe(result, extension.owner)
    raise unless observe(relation, extension.owner) == before
    { state:, path:, op:, before:, after: }
  end
end
# Check the reverse ordering as a separate check of the join assumption.
raise unless observe(base.joins(:customer).select(:status), extension.owner) ==
             observe(base.select(:status).joins(:customer), extension.owner)
sites = %i[select reselect joins].to_h do |name|
  path, at = base.method(name).source_location
  raise unless path.end_with?("/active_record/relation/query_methods.rb")
  [name, { line: at, digest: Digest::SHA256.file(path).hexdigest }]
end
source, at = Order.method(:placed).source_location
raise unless source.end_with?("/active_record/scoping/named.rb")
File.write("#{root}/selection_trace.json", JSON.pretty_generate({
  app: "app/models/order.rb", digest: Digest::SHA256.file(file).hexdigest, line:, sites:,
  named: { line: at, digest: Digest::SHA256.file(source).hexdigest }, schema: queries.fetch("schema_sha256"),
  block_select: "Array", rows:
}))

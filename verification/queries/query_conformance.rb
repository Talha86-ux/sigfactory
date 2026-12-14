# frozen_string_literal: true

# Sample one symbol per call on two concrete receivers. Force SQL so a
# deferred association error cannot be mistaken for a successful query.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"

root = ARGV.fetch(0)
data = JSON.parse(File.read("#{root}/query_bodies.json"))
raise unless data.fetch("lock") == Digest::SHA256.file(Rails.root.join("Gemfile.lock")).hexdigest
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!
customer = Customer.create!(name: "Query")
order = Order.create!(customer:, total: Money.new(100))
proxy = customer.orders
columns = Order.column_names.grep(/\A[a-z_]\w*\z/)
associations = Order.reflect_on_all_associations.reject(&:polymorphic?).map { _1.name.to_s }
raise unless associations.include?("customer") && columns.include?("placed_at")
path = File.join(Gem.loaded_specs.fetch("activerecord").full_gem_path, "lib/active_record/relation/query_methods.rb")
digest = Digest::SHA256.file(path).hexdigest

def trace_call(path, row, receiver, *args)
  calls = []
  returned = nil
  tracer = TracePoint.new(:call, :return) do |tp|
    next unless tp.path == path
    next unless [row.dig("target", "original"), "check_if_method_has_arguments!", row.fetch("bang")].include?(tp.method_id.to_s)
    if tp.event == :call
      calls << [tp.method_id.to_s, tp.lineno]
    elsif tp.method_id.to_s == row["bang"]
      raise unless tp.return_value.equal?(tp.self)
      returned = tp.return_value
    end
  end
  result = tracer.enable { receiver.public_send(row.fetch("key").last, *args) }
  raise "Expected guard rejection" if args.empty?
  raise unless calls.include?([row.fetch("bang"), row.fetch("bang_line")])
  raise unless result.equal?(returned) && result.is_a?(ActiveRecord::Relation) && result.model == Order
  result
rescue ArgumentError => e
  raise unless args.empty? && e.message.include?("must contain arguments")
  e.message
ensure
  raise "Changed dispatch #{calls.inspect} #{row.dig("target", "original")}" unless calls.last(args.empty? ? 2 : 3).first(2) == [[row.dig("target", "original"), row.dig("target", "site", "line")],
                                                   ["check_if_method_has_arguments!", row.fetch("helper")]]
end

rows = data.fetch("rows").map do |row|
  name = row.fetch("key").last
  raise unless row.dig("target", "site", "sha256") == digest
  receiver = { "all" => Order, "scope" => proxy }.fetch(row.fetch("via"))
  wrapper = receiver.public_method(name)
  raise unless wrapper.owner.name == row.dig("wrapper", "owner") && wrapper.source_location.last == row.dig("wrapper", "site", "line")
  empty = trace_call(path, row, receiver)
  kind, args = case name
               when "order", "reorder", "group", "regroup", "reselect"
                 ["columns", columns]
               when "includes", "joins", "preload", "eager_load", "left_outer_joins", "left_joins"
                 ["associations", associations]
               else
                 next row.merge(empty:, reason: "no argument domain")
               end
  samples = args.map do |arg|
    result = trace_call(path, row, receiver, arg.to_sym)
    result.load
    raise unless result.loaded? && result.all? { _1.is_a?(Order) }
    { symbol: arg, records: result.size }
  end
  row.merge(empty:, kind:, samples:)
end
raise unless rows.size == 32
raise unless Order.reorder(nil).is_a?(ActiveRecord::Relation)
bad = Order.joins(:missing_association)
raise unless bad.is_a?(ActiveRecord::Relation)
begin
  bad.load
  raise "Expected delayed error"
rescue ActiveRecord::ConfigurationError => e
  delayed = e.message
end
raise unless order.persisted?
File.write("#{root}/query_conformance.json", JSON.pretty_generate({ rows:, delayed:, nil_is_one_argument: true,
  schema_sha256: Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest }))

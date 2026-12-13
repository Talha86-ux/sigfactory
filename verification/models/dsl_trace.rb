# frozen_string_literal: true

# Observe direct model declarations during a normal shop boot. Copy values
# before Rails mutates options or wraps types. Never execute a second DSL call.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")

def describe(value)
  case value
  when Symbol, true, false then { literal: value.inspect }
  when ActiveModel::Type::Value
    type = value.class
    result = { type: type.name, parent: type.superclass.name }
    if type == TypedId::Type
      id = value.id_class
      raise unless id.instance_variable_get(:@type).equal?(value) && id.method(:type).parameters.empty?
      init = type.instance_method(:initialize)
      reader = type.instance_method(:id_class)
      raise unless init.parameters == [[:req, :id_class]] && reader.parameters.empty?
      raise unless value.instance_variable_get(:@id_class).equal?(id) && !type.method_defined?(:id_class=)
      file, line = id.method(:type).source_location
      raise unless [init, reader].all? { _1.owner == type && _1.source_location.first == file }
      result[:storage] = { parameter: "id_class", init: init.source_location.last, reader: reader.source_location.last }
      result[:factory] = { owner: id.name, source: file.delete_prefix("#{Rails.root}/"), line:,
                           digest: Digest::SHA256.file(file).hexdigest }
    end
    result
  else { unsupported: value.class.name }
  end
end

events = []
stack = []
macros = %i[attribute alias_attribute primary_abstract_class belongs_to has_one has_many]
trace = TracePoint.new(:call, :return) do |t|
  next unless macros.include?(t.method_id) && Class === t.self && t.self < ActiveRecord::Base
  if t.event == :return
    row = stack.pop
    row[:returned] = t.return_value.class.name if row
    next
  end
  site = caller_locations(2, 1).first
  stack << nil
  next unless site.absolute_path&.start_with?("#{Rails.root}/app/models/")

  gem = Gem.loaded_specs.values.find { t.path.start_with?("#{_1.full_gem_path}/") }
  raise "Unknown macro origin" unless gem
  locals = t.binding
  args = []
  keywords = {}
  t.parameters.each do |kind, key|
    value = locals.local_variable_get(key)
    case kind
    when :req then args << describe(value)
    when :opt then args << describe(value) unless value.nil?
    when :keyrest then keywords = value.transform_values { describe(_1) }
    end
  end
  row = { receiver: t.self.name, parent: t.self.superclass.name, name: t.method_id,
          site: site.absolute_path.delete_prefix("#{Rails.root}/"), at: site.lineno,
          site_digest: Digest::SHA256.file(site.absolute_path).hexdigest,
          gem: gem.full_name, owner: t.defined_class.name, parameters: t.parameters,
          path: t.path.delete_prefix("#{gem.full_gem_path}/"), line: t.lineno,
          digest: Digest::SHA256.file(t.path).hexdigest, args:, keywords:,
          block: locals.eval("block_given?") }
  stack[-1] = row
  events << row
end
trace.enable(target_thread: Thread.current) { Rails.application.eager_load! }
raise unless stack.empty?
events.each do |row|
  model = Object.const_get(row[:receiver])
  name = row[:args].first&.fetch(:literal)&.delete_prefix(":")
  row[:effect] = case row[:name]
  when :primary_abstract_class then ActiveRecord.application_record_class == model
  when :alias_attribute then model.attribute_aliases[name] == row[:args].last.fetch(:literal).delete_prefix(":")
  when :attribute
    cast = model.type_for_attribute(name)
    row[:cast] = cast.class.name
    model.attribute_types.key?(name) && (row[:args][1][:type] == cast.class.name || row[:args][1][:literal] == cast.type.inspect)
  else model.reflect_on_association(name)&.macro == row[:name]
  end
end
puts JSON.pretty_generate(events)

# Rails accepts both declarations. A swapped type changes an integer cast
# and rejects the correct key only when the attribute is read.
class SwappedOrderKey < Order
  attribute :customer_id, Order::Id.type
end
raise unless Order.new(customer_id: 1).customer_id.instance_of?(Customer::Id)
raise unless SwappedOrderKey.new(customer_id: 1).customer_id.instance_of?(Order::Id)
wrong = SwappedOrderKey.new(customer_id: Customer::Id[1])
begin
  wrong.customer_id
  raise "swapped key accepted"
rescue TypeError => e
  raise unless e.message.include?("Order::Id")
end

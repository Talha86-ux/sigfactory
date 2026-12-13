# frozen_string_literal: true

# Exercise direct storage, model casting and database decoding separately.
# A .type instance is a factory for exactly one concrete id class.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!
item = JSON.parse(File.read(ARGV.fetch(0))).fetch("verified").find { _1["owner"] == "TypedId" }
path = Rails.root.join(item.fetch("path")).to_s
raise unless Digest::SHA256.file(path).hexdigest == item["sha256"]
keys = TypedId.descendants.sort_by(&:name)
raise unless keys.map(&:name) == item.fetch("subclasses").sort
rows = keys.map do |key|
  type = key.type
  raise unless type.instance_of?(TypedId::Type) && type.id_class == key && key.type.equal?(type)
  raise unless key.method(:new).owner == Class && key.instance_method(:initialize).owner == TypedId
  methods = [key.method(:[]), key.method(:type), *%i[cast serialize deserialize].map { type.method(_1) }]
  lines = methods.to_h do |method|
    raise unless method.source_location.first == path
    raise unless method.owner == (method.receiver == key ? TypedId.singleton_class : TypedId::Type)
    [method.name, method.source_location.last]
  end
  values = [nil, false, -10, +"017", Object.new]
  values.each do |value|
    wrapped = key[value]
    raise unless wrapped.instance_of?(key) && wrapped.value.equal?(value)
    raise unless type.cast(wrapped).equal?(wrapped) && type.serialize(wrapped).equal?(value)
  end
  others = keys.reject { _1 == key }
  others.each do |other|
    %i[cast serialize].each do |method|
      begin
        type.public_send(method, other[1])
        raise "Wrong key accepted"
      rescue TypeError => e
        raise unless e.message.include?(key.name)
      end
    end
  end
  raise unless type.cast(nil).nil? && type.serialize(nil).nil? && type.deserialize(nil).nil?
  raise unless type.cast(12) == key[12] && type.deserialize(12) == key[12]
  raise unless type.cast("-1").nil? && type.deserialize("-1") == key[-1]
  matrix = (0..99).map do |n|
    text = format("0%02d", n)
    cast = type.cast(text)
    raise unless cast == key[n] && type.serialize(text) == n
    decoded = begin
      type.deserialize(text).value
    rescue ArgumentError
      nil
    end
    { text:, cast: cast.value, decoded: }
  end
  { key: key.name, lines:, identity: values.size, rejected: others.map(&:name), matrix: }
end
id = Customer::Id["017"]
order = Order.new(customer_id: id)
raise unless order.customer_id.equal?(id)
order.save!(validate: false)
raise unless order.reload.customer_id == Customer::Id[17]
puts JSON.pretty_generate({ source: item.fetch("sha256"), rows:, reloaded: order.customer_id.value })

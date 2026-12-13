# frozen_string_literal: true

# Refine the shop's qualified SQL projections only. A later association
# read uses the original nilable record contract, even after an inner join.
require_relative "../dependencies/inventory"
require "json"

module Joins
  METHODS = { "joins" => "Inner", "left_joins" => "Left", "left_outer_joins" => "Left" }.freeze
  DECODERS = {
    "ActiveModel::Type::String" => %w[string String],
    "ActiveModel::Attributes::Normalization::NormalizedValueType" => %w[string String],
    "UpcaseString" => %w[string String],
    "ActiveRecord::ConnectionAdapters::SQLite3Adapter::SQLite3Integer" => %w[integer Integer]
  }.freeze

  def self.field(column, outer, tags)
    name, nullable, sql, decoder, key = column.fetch_values("name", "nullable", "sql", "decoder", "key")
    raise unless name.match?(/\A(?:orders|customers|coupons)\.[a-z_]+\z/) && [true, false].include?(nullable)
    if decoder == "TypedId::Type"
      raise unless sql == "integer" && { "orders.id" => "Order::Id", "customers.id" => "Customer::Id" }.fetch(name) == key
      expected, type = key, "::#{key}[::Integer]"
    else
      db, expected = DECODERS.fetch(decoder)
      raise unless sql == db && !key
      type = "::#{expected}"
    end
    nilable = nullable || (outer && !name.start_with?("orders."))
    raise "Missing decoder evidence" unless tags.include?(expected)
    raise "Incompatible sample" unless (tags - (nilable ? [expected, "NilClass"] : [expected])).empty?
    type + (nilable ? "?" : "")
  end

  def self.signature(probe, outer)
    fields, tags = probe.fetch_values("fields", "tags")
    raise unless (1..2).cover?(fields.size) && tags.all? { _1.size == fields.size }
    types = fields.map.with_index { |col, i| field(col, outer, tags.map { _1.fetch(i) }) }
    item = types.one? ? types.first : "[#{types.join(', ')}]"
    "(#{fields.map { _1.fetch('name').inspect }.join(', ')}) -> ::Array[#{item}]"
  end

  def self.render(text, rows)
    interfaces = {}
    METHODS.each do |method, kind|
      group = rows.select { _1.fetch("method") == method }
      raise unless group.map { _1.fetch("association") }.sort == %w[coupon customer]
      arms = group.map do |row|
        target = { "customer" => "Customer", "coupon" => "Coupon" }.fetch(row.fetch("association"))
        raise unless row.fetch("target") == target
        name = "::Order::_#{kind}#{target}"
        signatures = row.fetch("probes").map { signature(_1, kind == "Left") }
        raise unless signatures.size == 5 && signatures.uniq.size == 5
        raise if interfaces.key?(name) && interfaces[name] != signatures
        interfaces[name] = signatures
        "(:#{row.fetch('association')}) -> (::ActiveRecord::Relation & #{name})"
      end
      prefix = "  def self.#{method}: "
      line = text.lines.find { _1.start_with?(prefix) } or raise "Missing method"
      raise unless line.include?(":customer") && line.include?(":coupon")
      text = text.sub(line, prefix + arms.join("\n    | ") + "\n    | " + line.delete_prefix(prefix))
    end
    interfaces.each do |name, signatures|
      text += "\ninterface #{name}\n  def first!: () -> ::Order\n  def pluck: #{signatures.join("\n    | ")}\nend\n"
    end
    text
  end

  def self.check_source(trace, inventory, cache)
    gem = inventory.fetch("gems").find { _1["name"] == "activerecord" }
    file = File.join(cache, "#{gem.fetch('id')}.gem")
    raise unless Digest::SHA256.file(file).hexdigest == gem.fetch("sha256")
    Inventory.sources(file) do |path, entry|
      next unless path == "lib/active_record/relation/calculations.rb"
      source = entry.read
      site = trace.fetch("pluck")
      raise unless site.fetch("digest") == Digest::SHA256.hexdigest(source) && site.fetch("owner") == "ActiveRecord::Calculations"
      raise unless source.lines.fetch(site.fetch("line") - 1).strip == "def pluck(*column_names)"
      return
    end
    raise "Missing pluck implementation"
  end
end

if $PROGRAM_NAME == __FILE__
  root, cache = ARGV
  trace = JSON.parse(File.read("#{root}/join_trace.json"))
  Joins.check_source(trace, JSON.parse(File.read("#{root}/source.json")), cache)
  File.write("#{root}/joined.rbs", Joins.render(File.read("#{root}/queries.rbs"), trace.fetch("rows")))
end

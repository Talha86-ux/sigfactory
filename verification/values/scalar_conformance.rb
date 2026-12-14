# frozen_string_literal: true

ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
column = :coupon_id

counts = Hash.new(0)
STDIN.each_line do |line|
  kind, *args, expected = line.split
  counts[kind] += 1
  case kind
  when "slice"
    size, offset, length = args.map { Integer(_1) }
    ["a", "é", "𐀀", " "].each do |char|
      slice = (char * size)[offset, length]
      actual = slice ? slice.length.to_s : "nil"
      raise line unless actual == expected
    end
  when "clamp"
    value, lower, upper = args.map { _1 == "nil" ? nil : Integer(_1) }
    actual = begin
      value.clamp(lower, upper).to_s
    rescue ArgumentError
      "raised"
    end
    raise line unless actual == expected
  when "guard"
    clears, snapshot = args.map { _1 == "true" }
    order = Order.new(column => 3)
    saved = order.public_send(column)
    raise unless saved == 3
    converter = Object.new
    converter.define_singleton_method(:to_i) do
      order.public_send("#{column}=", nil) if clears
      4
    end
    value = converter.to_i
    bound = snapshot ? saved : order.public_send(column)
    raise line unless (bound&.to_s || "nil") == expected
    raise line unless value.clamp(0, bound).to_s == (expected == "nil" ? "4" : expected)
  else
    raise line
  end
end
raise unless counts == { "slice" => 120, "guard" => 4, "clamp" => 64 }
raise unless ["", " ", "\u00a0", "x", " x "].map(&:blank?) == [true, true, true, false, false]
puts "480 CRuby slices, 64 clamp cases, 4 Rails guard cases and 5 Active Support blank? cases matched"

# frozen_string_literal: true

# Runs the cases that Scalars.lean prints on the bundle's own Ruby and
# Active Support: slices of strings of one-byte, two-byte, four-byte, and
# blank characters, clamp with integer and nil bounds, and a guard on an
# attribute that a conversion clears between two reads. It also runs
# blank? on the strings the model leans on. It boots the application for
# Active Record and makes the one table it writes, in memory.

require_relative "../../../conformance"

Contracts::Conformance.run("scalars", database: :memory, plan: :required) do |check|
  if check.part?(:blank)
    blank = File.join(Gem.loaded_specs.fetch("activesupport").full_gem_path, "lib/active_support/core_ext/object/blank.rb")
    check.holds("blank? is the one of the locked file") { String.instance_method(:blank?).source_location&.first == blank }
    check.holds("blank? gives true for empty and blank strings and false for text") do
      check.observing { ["", " ", " ", "x", " x "].map(&:blank?) } == [true, true, true, false, false]
    end
  end

  # The inputs of the cases, as the model's main prints them.
  number = ->(word) { word == "nil" ? nil : Integer(word) }
  slices = [0, 1, 2, 4].product([-5, -1, 0, 1, 4, 5], [-1, 0, 1, 3, 40]).to_h { ["slice #{_1.join(' ')}", _1] }
  guards = [false, true].product([false, true]).to_h { ["guard #{_1.join(' ')}", _1] }
  bounds = %w[nil -2 0 3]
  clamps = %w[-4 0 1 5].product(bounds, bounds).to_h { ["clamp #{_1.join(' ')}", _1.map(&number)] }

  # A conversion that clears the attribute between the guard and a second
  # read; a local snapshot keeps the value that the guard saw.
  check.table(:scalar_orders) { |t| t.integer :coupon_id }
  order_class = Class.new(ActiveRecord::Base) { self.table_name = "scalar_orders" }
  guard = lambda do |clears, snapshot|
    order = order_class.new(coupon_id: 3)
    saved = order.coupon_id
    converter = Object.new
    converter.define_singleton_method(:to_i) do
      order.coupon_id = nil if clears
      4
    end
    value = converter.to_i
    bound = snapshot ? saved : order.coupon_id
    check.holds("clamp with the bound read after the guard gives the bound, or the value for nil") do
      value.clamp(0, bound) == (bound || value)
    end
    bound&.to_s || "nil"
  end

  inputs = slices.transform_values { [:slice, _1] }.merge(clamps.transform_values { [:clamp, _1] }, guards.transform_values { [:guard, _1] })
  check.cases(inputs) do |_key, (kind, arguments)|
    case kind
    when :slice
      size, offset, length = arguments
      %w[a é 𐀀 \ ].map do |char|
        slice = (char * size)[offset, length]
        slice ? slice.length.to_s : "nil"
      end
    when :clamp
      value, lower, upper = arguments
      begin
        value.clamp(lower, upper).to_s
      rescue ArgumentError
        "raised"
      end
    when :guard
      guard.call(*arguments)
    end
  end
end

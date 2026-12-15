# frozen_string_literal: true

# Observe Ruby's block receiver and member lookup on a shop value.
# No application class or gem defines the reader.

require_relative "../../conformance"

Contracts::Conformance.run("data_members", application: false) do |check|
  item = check.observing do
    Data.define(:price) do
      def amount = price
    end
  end
  check.holds("the new class owns the method") { item.superclass == Data && item.instance_method(:amount).owner == item }
  check.holds("the method sees the reader") { item.new(7).amount == 7 }
  check.holds("the constructor accepts positional and named members") do
    item.new(price: 7) == item[7] && item[price: 7] == item.new(7)
  end
end

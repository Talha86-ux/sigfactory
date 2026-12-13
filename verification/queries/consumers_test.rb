# frozen_string_literal: true

# Receiver sets retain ties and do not infer capabilities from parameter
# spelling or calls on a local that was subsequently rebound.
require "minitest/autorun"
require_relative "consumers"

class ConsumersTest < Minitest::Test
  def infer(methods)
    inventory = { "A" => { "methods" => %w[orders email] }, "B" => { "methods" => %w[orders] } }
    Consumers.scan("class Demo\n#{methods}\nend", inventory)
  end

  def test_ties_and_combined_constraints
    rows = infer(<<~RUBY)
      def initialize(buyer) = @saved = buyer
      def items = @saved.orders
      def print(order) = [order.email, order.orders]
      def none(x) = x.unknown
    RUBY
    assert_equal %w[A B], rows.fetch("initialize.buyer")[:candidates]
    assert_equal %w[A], rows.fetch("print.order")[:candidates]
    assert_empty rows.fetch("none.x")[:candidates]
  end

  def test_ownership
    rows = infer(<<~RUBY)
      def self.print(x) = x.email
      def run(x)
        x = x.orders
        x.email
      end
    RUBY
    assert_equal ["run.x"], rows.keys
    assert_equal %w[A B], rows.fetch("run.x")[:candidates]
  end
end

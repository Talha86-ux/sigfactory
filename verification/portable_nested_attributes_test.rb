# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_nested_attributes"

class PortableNestedAttributesTest < Minitest::Test
  def scan(source)
    klass = PortableSchema.parse("class Order\n#{source}\nend").first
    edge = { kind: :has_many, name: "line_items", type: "::LineItem::_Rows", target: "LineItem", foreign_key: "order_id" }
    order = { owner: "Order", columns: [], associations: [edge] }
    item = { owner: "LineItem", columns: [
      { name: "id", type: "::Integer?" },
      { name: "order_id", type: "::Integer?" },
      { name: "unit_price", type: "::Money?", input_type: "(::Money | ::Integer)?" }
    ] }
    PortableNestedAttributes.scan(order, klass, { "LineItem" => item }, [edge], { "nested_attributes" => true })
  end

  def test_reuses_payload_types_and_excludes_the_parent_foreign_key
    row = scan("accepts_nested_attributes_for :line_items").fetch(0)
    assert_equal({ "id" => "(::Integer | ::String)?", "unit_price" => "(::Money | ::Integer)?" }, row.fetch(:columns))
    assert_equal "::Array[::Order::line_items_nested_attributes]", row.fetch(:input)
  end

  def test_keeps_options_and_overridden_writers_unresolved
    assert_empty scan("accepts_nested_attributes_for :line_items, allow_destroy: true")
    assert_empty scan("accepts_nested_attributes_for :line_items\n def line_items_attributes=(attrs); end")
  end
end

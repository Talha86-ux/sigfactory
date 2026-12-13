# frozen_string_literal: true

# Test the decoder boundary and independent tuple positions without Rails.
require "minitest/autorun"
require_relative "joins"

class JoinsTest < Minitest::Test
  def key(table)
    { "name" => "#{table}.id", "nullable" => false, "sql" => "integer",
      "decoder" => "TypedId::Type", "key" => table == "orders" ? "Order::Id" : "Customer::Id" }
  end

  def test_outer_tuple
    fields = [key("orders"), key("customers")]
    tags = [%w[Order::Id Customer::Id], %w[Order::Id NilClass]]
    probe = { "fields" => fields, "tags" => tags }
    assert_equal '("orders.id", "customers.id") -> ::Array[[::Order::Id[::Integer], ::Customer::Id[::Integer]?]]',
                 Joins.signature(probe, true)
    assert_raises(RuntimeError) { Joins.signature(probe, false) }
    assert_raises(RuntimeError) { Joins.signature(probe.merge("tags" => [%w[Order::Id]]), true) }
  end

  def test_nullable_without_missing_sample
    field = { "name" => "customers.email", "nullable" => true, "decoder" => "ActiveModel::Type::String",
              "sql" => "string", "key" => nil }
    [true, false].each do |outer|
      assert_equal "::String?", Joins.field(field, outer, ["String"])
    end
    assert_equal "::Customer::Id[::Integer]?", Joins.field(key("customers"), true, ["Customer::Id"])
    assert_equal "::Customer::Id[::Integer]", Joins.field(key("customers"), false, ["Customer::Id"])
  end

  def test_unverified_decoders
    assert_raises(RuntimeError) { Joins.field(key("orders"), true, ["NilClass"]) }
    assert_raises(RuntimeError) { Joins.field(key("customers"), true, ["Order::Id"]) }
    assert_raises(RuntimeError) { Joins.field(key("customers").merge("key" => "Order::Id"), true, ["Order::Id"]) }
    assert_raises(KeyError) { Joins.field(key("customers").merge("decoder" => "UserType"), true, ["Customer::Id"]) }
  end
end

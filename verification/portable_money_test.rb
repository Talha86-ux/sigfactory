# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_money"

class PortableMoneyTest < Minitest::Test
  def bindings(source, kind = :integer)
    path = "app/models/price.rb"
    model = { owner: "Price", path:, columns: [{ name: "amount", kind: }] }
    PortableMoney.bindings({ path => "class Price\n#{source}\nend" }, [model])
  end

  def test_separates_money_reader_from_integer_input
    row = bindings("attribute :amount, Money::Type.new").fetch(0)
    assert_equal ["::Money?", "(::Money | ::Integer)?"], row.values_at(:read, :input)
  end

  def test_leaves_other_columns_and_overridden_readers_unresolved
    assert_empty bindings("attribute :amount, Money::Type.new", :string)
    assert_empty bindings("attribute :amount, Money::Type.new\ndef amount = 1")
    assert_empty bindings("attribute :amount, Money::Type.new\nattribute :amount, :integer")
  end
end

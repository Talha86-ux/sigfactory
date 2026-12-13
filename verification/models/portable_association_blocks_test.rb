# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_schema"
require_relative "portable_association_blocks"

class PortableAssociationBlocksTest < Minitest::Test
  def contract(method, reserved = [])
    call = PortableSchema.parse("has_many :orders do\n#{method}\nend").first
    PortableAssociationBlocks.method_contract(call.block, reserved)
  end

  def test_recovers_literal_enum_filter_and_money_column
    row = contract('def paid_total = where(status: "paid").sum(:total)')
    assert_equal({ column: "total", field: "status", value: "paid",
      name: "paid_total", type: "(::Money | 0)", line: 2 }, row)
  end

  def test_leaves_dynamic_blocks_and_relation_overrides_unresolved
    assert_nil contract('def paid_total(status) = where(status: status).sum(:total)')
    assert_nil contract('def paid_total = where(status: "paid").sum(column)')
    assert_nil contract('def paid_total = where(status: "paid", id: 1).sum(:total)')
    assert_nil contract('def where = where(status: "paid").sum(:total)', ["where"])
  end
end

# frozen_string_literal: true

class LineItem < ApplicationRecord
  attribute :order_id, Order::Id.type
  attribute :unit_price, Money::Type.new

  belongs_to :order

  # An item answers what its order answers, such as summary.
  delegate_missing_to :order

  # What runs before the row is written: a block, a method, and a writer
  # of the model's own.
  before_validation { self.sku = sku.to_s.strip }
  before_save :upcase_sku

  private

  def quantity_text=(text)
    self.quantity = Integer(text, exception: false) || 0
  end

  def upcase_sku = self.sku = sku.to_s.upcase
end

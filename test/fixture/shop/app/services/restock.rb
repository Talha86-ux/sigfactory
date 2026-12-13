# frozen_string_literal: true

# Restocks what a customer ordered. No signature of the app types it, so
# sigfactory cannot check a query on what it keeps or on what it is given.
class Restock
  def initialize(customer)
    @customer = customer
  end

  def shipped = @customer.orders.where(status: "shipped")

  def skus(order) = order.line_items.pluck(:sku)

  def sold_out = LineItem.where(quantity: 0).pluck(:sku)
end

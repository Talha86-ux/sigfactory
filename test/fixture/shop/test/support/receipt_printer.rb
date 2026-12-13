# frozen_string_literal: true

# Prints what a test reads back of an order. No signature types what it is
# given, so sigfactory cannot check a query on it.
class ReceiptPrinter
  def heading(customer) = "#{customer.email}: #{customer.orders.where(status: "paid").count} paid"

  def lines(order) = order.line_items.where(quantity: 1).pluck(:sku) + [order.total.cents.to_s]

  def latest(order)
    order = order.customer.last_order || order
    order.line_items.pluck(:sku)
  end
end

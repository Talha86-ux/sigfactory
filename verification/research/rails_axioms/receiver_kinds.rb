# frozen_string_literal: true

# Runs inside a booted copy of the shop fixture (bin/rails runner) and
# prints, for each spawn method and each kind of receiver, the class of
# the result. It is the evidence for the receiver-kind table of the
# journal entry: the result's kind follows the receiver, and an
# association's receiver gives an association relation, which is not a
# subclass of the model's own relation class.
#
#   bin/rails runner <checkout>/verification/research/rails_axioms/receiver_kinds.rb
#
# Boundary: it writes two rows into the copy's development database and
# reads nothing of the app but Customer, Order and OrderListing.

customer = Customer.new(name: "Tea House", email: "tea@example.com").tap { _1.save!(validate: false) }
order = Order.new(customer: customer, total: 100, placed_at: Time.now).tap { _1.save!(validate: false) }
relation = Order.const_get(:ActiveRecord_Relation)

calls = {
  "limit" => [2], "offset" => [1], "distinct" => [], "all" => [], "readonly" => [], "lock" => [],
  "reverse_order" => [], "unscope" => [:order], "references" => [:customer], "strict_loading" => [],
  "annotate" => ["x"], "from" => ["orders"], "extending" => [Module.new], "merge" => [Order.where(id: 1)],
  "with" => [{ recent: Order.where(id: 1) }], "in_order_of" => [:id, [1]]
}
receivers = {
  "class" => -> { Order },
  "relation" => -> { Order.where.not(id: nil) },
  "proxy" => -> { customer.orders },
  "association relation" => -> { customer.orders.where.not(id: nil) },
  "class under scoping" => -> { customer.orders.where.not(id: nil).scoping { Order.all } }
}
rows = receivers.flat_map do |kind, receiver|
  calls.map do |name, args|
    result = receiver.call.public_send(name, *args)
    [kind, name, result.instance_of?(relation) ? "model relation" : result.class.superclass.name, result.respond_to?(:heading)]
  rescue NoMethodError => e
    [kind, name, "raises #{e.class}", false]
  end
end
rows.group_by { _1[0] }.each do |kind, group|
  group.group_by { _1[2..] }.each do |(result, extension), same|
    puts "#{kind}: #{result}#{extension ? " (answers OrderListing#heading)" : ""}: #{same.map { _1[1] }.join(", ")}"
  end
end
puts "merge with an Array gives #{Order.merge([order]).class}"
puts "customer.orders.placed is a model relation: #{customer.orders.placed.is_a?(relation)}; answers heading: #{customer.orders.placed.respond_to?(:heading)}"

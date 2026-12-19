# An extension module may define nothing of its own and still answer
# first on the relation it extends: its extended hook defines the method on
# that one relation. So a module with any method on itself is not read as a
# plain extension.
# The values are what Active Record 8.1 gives at run time.
# [name, nil, run-time value, target]
SHOP = {
  "write" => {
    "app/models/odd_finders.rb" => "module OddFinders\n  def self.extended(rel) = rel.define_singleton_method(:first) { |*| :odd }\nend\n"
  },
  "insert" => [
    ["app/models/customer.rb", "  normalizes :email", <<~RUBY.gsub(/^(?=.)/, "  ")]
      has_many :odd_orders, class_name: "Order", extend: OddFinders

      def h0 = orders.where(id: 1).first
      def h1 = odd_orders.where(id: 1).first
      def h2 = odd_orders.first

    RUBY
  ]
}.freeze
CASES = [
  ["h0 control, no extension", nil, "nil", "Customer#h0"],
  ["h1 extended hook first on the association relation", nil, ":odd", "Customer#h1"],
  ["h2 extended hook first on the collection", nil, ":odd", "Customer#h2"]
].freeze

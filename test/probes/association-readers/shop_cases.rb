# An association that extends its relation (extend:, a block, or
# extending in its scope) answers first, take, and each from the
# extension, so a finder on that relation does not return a record.
# The values are what Active Record 8.1 gives at run time.
# [name, nil, run-time value, target]
SHOP = {
  "write" => {
    "app/models/odd_finders.rb" => "module OddFinders\n  def first(*) = :odd\n  def take(*) = :odd\n  def each(*) = :odd\nend\n"
  },
  "insert" => [
    ["app/models/customer.rb", "  normalizes :email", <<~RUBY]
      has_many :odd_orders, class_name: "Order", extend: OddFinders
      has_many :blk_orders, class_name: "Order" do
        def first(*) = :blk
      end
      has_many :sc_orders, -> { extending(OddFinders) }, class_name: "Order"

      def p0 = orders.where(id: 1).first
      def p1 = odd_orders.where(id: 1).first
      def p2 = blk_orders.where(id: 1).first
      def p3 = sc_orders.where(id: 1).first
      def p4 = odd_orders.where(id: 1).take
      def p5 = sc_orders.where(id: 1).each { }
      def p7 = Order.extending(OddFinders).where(id: 1).first
    RUBY
  ]
}.freeze
CASES = [
  ["p0 control, no extension", nil, "nil", "Customer#p0"],
  ["p1 extend: first", nil, ":odd", "Customer#p1"],
  ["p2 block extension first", nil, ":blk", "Customer#p2"],
  ["p3 extending in the scope first", nil, ":odd", "Customer#p3"],
  ["p4 extend: take", nil, ":odd", "Customer#p4"],
  ["p5 extending in the scope each", nil, ":odd", "Customer#p5"],
  ["p7 extending on the model", nil, ":odd", "Customer#p7"]
].freeze

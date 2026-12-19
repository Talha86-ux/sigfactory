# update_all and delete_all return the adapter's count only when the
# relation that answers them is Active Record's own. An association's or a
# scope's extension, a default scope that extends, a model's own `all`,
# and the model's relation class reopened answer first.
# The values are what Active Record 8.1 gives at run time.
# [name, nil, run-time value, target]
SHOP = {
  "write" => {
    "app/models/odd_counts.rb" => "module OddCounts\n  def update_all(*) = :odd\n  def delete_all(*) = :odd\nend\n",
    "config/initializers/order_relation.rb" => "Rails.application.config.to_prepare do\n  Order.relation_delegate_class(ActiveRecord::Relation).class_eval do\n    def update_all(*) = :rel\n  end\nend\n"
  },
  "insert" => [
    ["app/models/customer.rb", "  normalizes :email", <<~RUBY.gsub(/^(?=.)/, "  ")],
      has_many :odd_orders, class_name: "Order", extend: OddCounts
      has_many :blk_orders, class_name: "Order" do
        def update_all(*) = :blk
        def delete_all(*) = :blk
      end
      has_many :sc_orders, -> { extending(OddCounts) }, class_name: "Order"

      def r0 = Customer.where(id: 0).update_all(email: "x")
      def r1 = odd_orders.where(id: 0).update_all(status: "x")
      def r2 = blk_orders.where(id: 0).update_all(status: "x")
      def r3 = sc_orders.where(id: 0).update_all(status: "x")
      def r4 = Customer.extending(OddCounts).update_all(email: "x")
      def r5 = Customer.where(id: 0).extending(OddCounts).delete_all
      def r6 = sc_orders.update_all(status: "x")
      def r7 = Order.where(id: 0).update_all(status: "x")
      def r8 = Comment.update_all(body: "x")
      def r9 = Comment.where(id: 0).delete_all
      def r10 = Coupon.update_all(code: "x")
      def r11 = Customer.where(id: 0).delete_all

    RUBY
    ["app/models/comment.rb", "  belongs_to :commentable", "  default_scope { extending(OddCounts) }\n"],
    ["app/models/coupon.rb", "  attribute :code", "  def self.all = super.extending(OddCounts)\n"]
  ]
}.freeze
CASES = [
  ["r0 control update_all", nil, "0", "Customer#r0"],
  ["r1 extend: update_all", nil, ":odd", "Customer#r1"],
  ["r2 block update_all", nil, ":blk", "Customer#r2"],
  ["r3 scope extending update_all", nil, ":odd", "Customer#r3"],
  ["r4 extending update_all", nil, ":odd", "Customer#r4"],
  ["r5 extending delete_all", nil, ":odd", "Customer#r5"],
  ["r6 collection with extending scope", nil, ":odd", "Customer#r6"],
  ["r7 relation class reopened", nil, ":rel", "Customer#r7"],
  ["r8 default_scope extending update_all", nil, ":odd", "Customer#r8"],
  ["r9 default_scope extending delete_all", nil, ":odd", "Customer#r9"],
  ["r10 model all extends", nil, ":odd", "Customer#r10"],
  ["r11 control delete_all", nil, "0", "Customer#r11"]
].freeze

# frozen_string_literal: true

# Check the real deferred commands and their bodies together with mutations.
require_relative "../../lib/sigfactory/scarp_project"
require_relative "scopes"
require "tmpdir"
require "fileutils"

root = ARGV.fetch(0)
report = JSON.parse(File.read("#{root}/scopes.json"))
source = File.readlines("#{DSL::ROOT}/app/models/customer.rb")
coupon = File.readlines("#{DSL::ROOT}/app/models/coupon.rb")
# The block the annotation is checked on. A line number here went stale
# when comments were added above the association, and the truncated block
# then had no def for Implements to mark.
coupon_block = coupon.drop_while { !_1.lstrip.start_with?("has_many :orders do") }.take(5)
raise "coupon association block moved" unless coupon_block.map(&:strip) == [
  "has_many :orders do", "def paid_total", 'where(status: "paid").sum(:total)', "end", "end"
]
code = <<~RUBY
  class Customer
  #{source.fetch(8).strip}
  #{source.fetch(9).strip}
  end
  class Coupon
  #{coupon_block.join.rstrip}
  end
  class Uses
    def total(c) = (amount = c.orders.paid_total; amount.is_a?(Integer) ? amount : amount.cents)
    def title(c) = c.orders.heading
    def last(c) = c.last_order&.status
  end
  Customer.has_many :orders, -> { order(:missing) }, dependent: :destroy, extend: OrderListing
  Customer.has_one :last_order, -> { order(placed_at: :sideways) }, class_name: "Order"
  Customer.has_one :last_order, -> { 42 }, class_name: "Order"
  Coupon.has_many :orders
  class Wrong
    def total(c) = c.orders.paid_total
    def title(c) = c.orders.heading
    def last(c) = c.last_order.status
  end
  Customer.has_one :last_order, -> { nil }, class_name: "Order"
  Customer.has_one :last_order, -> { false }, class_name: "Order"
  Customer.has_one :last_order, -> { true }, class_name: "Order"
  Customer.has_one :last_order, -> { FakeOrder.new }, class_name: "Order"
  Coupon.new.orders.paid_total.cents
RUBY
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers.rbs app/constructors.rbs app/models.rbs scoped.rbs].each { FileUtils.cp("#{root}/#{_1}", "#{dir}/sig") }
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  File.write("#{dir}/sig/check.rbs", <<~RBS)
    class FakeOrder
      include ::Order::_ByPlacement
    end
    class Uses
      def total: (Coupon) -> Integer
      def title: (Customer) -> String
      def last: (Customer) -> String?
    end
    class Wrong
      def total: (Customer) -> Integer
      def title: (Coupon) -> String
      def last: (Customer) -> String?
    end
  RBS
  File.write("#{dir}/calls.rb", code)
  project = Sigfactory::Project.open(dir)
  Scopes.configure(project, report)
  raise unless project.checked_files == ["calls.rb"]
  annotated = project.source("calls.rb")
  raise unless annotated.include?("@implements ::Coupon::OrdersAssociationExtension") &&
               annotated.include?("@type self: ::Coupon::_Orders")
  expected = [[17, "Ruby::ArgumentTypeMismatch"], [18, "Ruby::UnresolvedOverloading"],
              [19, "Ruby::ArgumentTypeMismatch"], [20, "Ruby::RequiredBlockMissing"],
              [22, "Ruby::NoMethod"], [23, "Ruby::NoMethod"], [24, "Ruby::NoMethod"],
              [28, "Ruby::ArgumentTypeMismatch"], [29, "Ruby::ArgumentTypeMismatch"],
              [30, "Ruby::NoMethod"]]
  errors = project.diagnostics(untyped: true).map { |d,_| [d.line, d.id] }.sort
  raise errors.inspect unless errors == expected
  File.write("#{dir}/calls.rb", code.sub("sum(:total)", "sum(:sku)"))
  changed = Sigfactory::Project.open(dir)
  Scopes.configure(changed, report)
  errors = changed.diagnostics(untyped: true).map { |d,_| [d.line, d.id] }.sort
  raise errors.inspect unless errors == [[8, "Ruby::ArgumentTypeMismatch"], *expected]
  puts "Checked three declarations, three consumers, two fallbacks and eleven invalid uses including an extension body."
end

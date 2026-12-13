# frozen_string_literal: true

# Refine the base DSL report only for the three exercised shop bodies.
# Require their original source and the target and extension from reflection.
require_relative "../models/dsl"
require_relative "scope_rules"

module Scopes
  def self.command(row, binding, source)
    raise unless binding.values_at("receiver", "site", "at") == row.values_at("receiver", "site", "at")
    raise unless binding.fetch("target") == "Order"
    case [row.fetch("receiver"), row.fetch("name"), binding.fetch("extensions")]
    when ["Coupon", "has_many", ["Coupon::OrdersAssociationExtension"]]
      raise unless source.lines.map(&:strip) == ['has_many :orders do', 'def paid_total', 'where(status: "paid").sum(:total)', 'end', 'end']
      "(:orders) { () -> void } -> void"
    else raise "Unverified extension"
    end
  end

  def self.configure(project, report)
    name = report.fetch("definition")
    raise unless name == "Coupon::OrdersAssociationExtension"
    project.implementing(->(n) { n == name }, ->(n) { "::Coupon::_Orders" if n == name })
  end

  def self.render(rows, report, scalar_sum)
    orders = []
    rows.select { _1["unresolved"] }.each do |r|
      binding = report.fetch("bindings").find { _1.values_at("site", "at") == r.values_at("site", "at") }
      path = File.join(DSL::ROOT, r.fetch("site"))
      raise unless Digest::SHA256.file(path).hexdigest == r.fetch("site_digest")
      ast = Prism.parse_file(path).value
      call = ast.breadth_first_search do |n|
        n.is_a?(Prism::CallNode) && n.location.start_line == r.fetch("at") && n.name.to_s == r.fetch("name")
      end
      if r["block"]
        r["signature"] = command(r, binding, call.slice)
      else
        rule = ScopeRules.infer(call, binding)
        orders << rule
        r["signature"] = rule.fetch(:command)
      end
    end
    raise unless orders.size == 2 && orders.map { _1[:relation] }.uniq == ["::Order::_ByPlacement"]
    DSL.render(rows) + <<~RBS

      interface ::Order::_ByPlacement
        def order: #{orders.map { _1[:order] }.uniq.join("\n                 | ")}
      end

      module ::OrderListing
        def heading: () -> "Orders"
      end

      class ::Customer
        def orders: () -> ::OrderListing
        def last_order: () -> ::Order?
      end

      module ::Coupon::OrdersAssociationExtension
        def paid_total: () -> (#{scalar_sum})
      end

      interface ::Coupon::_Orders
        def where: (status: "paid") -> ::Coupon::_Paid
      end

      interface ::Coupon::_Paid
        def sum: (:total) -> (#{scalar_sum})
      end

      class ::Coupon
        def orders: () -> (::Coupon::_Orders & ::Coupon::OrdersAssociationExtension)
      end
    RBS
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  rows = JSON.parse(File.read("#{output}/app/dsl.json")).fetch("rows")
  report = JSON.parse(File.read("#{output}/scopes.json"))
  rule = JSON.parse(File.read("#{output}/aggregate_rule.json"))
  raise unless rule.fetch("column") == "Order.total"
  rbs = Scopes.render(rows, report, rule.fetch("scalar_sum"))
  raise if rbs.include?("untyped")
  File.write("#{output}/scoped.rbs", rbs)
end

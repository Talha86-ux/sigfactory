# frozen_string_literal: true

# Check both shop query paths and reject mistakes at the argument or use.
# No fixture signatures or collection can satisfy these probes.
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

Dir.mktmpdir do |root|
  Dir.mkdir("#{root}/sig")
  File.write("#{root}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  %w[sig/readers.rbs app/constructors.rbs app/models.rbs].each do |path|
    File.write("#{root}/sig/#{File.basename(path)}", File.read(File.join(ARGV.fetch(0), path)))
  end
  File.write("#{root}/sig/check.rbs", <<~RBS)
    class ModelCalls
      def count: () -> Integer
      def skus: () -> Array[String?]
      def label: () -> String?
      def customer: () -> String?
      def statuses: () -> Array[String?]
      def unsafe_label: () -> String
      def unsafe_item: () -> Array[String]
      def wrong_count: () -> String
      def recent: (Customer) -> Integer
      def skus_by_id: (Customer) -> Array[String]
      def sold_out: () -> Array[String]
    end
  RBS
  File.write("#{root}/calls.rb", <<~RUBY)
    class ModelCalls
      def count = Order.placed.where(customer_id: Customer.find_by!(email: "a@b").id).count
      def skus = Order.where(status: "pending").first!.line_items.pluck(:sku)
      def label = Order.where(status: :paid).first!.status
      def customer = Order.where(status: :paid).first!.customer&.name
      def statuses = Order.pluck(:status)
      def unsafe_label = Order.where(status: :paid).first!.status
      def unsafe_item = Order.where(status: :paid).first!.line_items.pluck(:sku)
      def wrong_count = Order.where(status: :paid).count
    end
    Order.where(statuz: :paid)
    Order.where(status: :unknown)
    Order.where(status: :paid).first!.customer.name
    Order.placed.where(customer_id: TypedId.new(1))
    Order.where(status: :paid).first!.line_items.pluck(:skuu)
    class ModelCalls
      def recent(c) = Order.where(customer: c, status: %w[paid shipped]).order(placed_at: :desc).includes(:line_items).count
      def skus_by_id(c) = LineItem.where(order_id: c.order_ids).pluck(:sku)
      def sold_out = LineItem.where(quantity: 0).pluck(:sku)
    end
    LineItem.where(quantity: "zero")
    LineItem.where(quantity: 0).pluck(:unknown)
  RUBY
  project = Sigfactory::Project.open(root)
  raise unless project.checked_files == ["calls.rb"]
  results = project.diagnostics(untyped: true).map { |d, _| [d.line, d.id] }.sort
  expected = (7..9).map { [_1, "Ruby::MethodBodyTypeMismatch"] } +
             [[11, "Ruby::UnresolvedOverloading"],
              [12, "Ruby::ArgumentTypeMismatch"], [13, "Ruby::NoMethod"],
              [14, "Ruby::ArgumentTypeMismatch"], [15, "Ruby::ArgumentTypeMismatch"],
              [21, "Ruby::ArgumentTypeMismatch"], [22, "Ruby::ArgumentTypeMismatch"]]
  raise results.inspect unless results == expected

  puts "The type checker accepted eight query paths and rejected ten invalid calls or uses."
end

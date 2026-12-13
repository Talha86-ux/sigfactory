# frozen_string_literal: true

# Infer candidate model receivers from direct calls, including a simple
# constructor store. Keep ties and require separate evidence for narrowing.
require "prism"
require "json"
require "digest"

module Consumers
  def self.scan(source, inventory)
    parsed = Prism.parse(source)
    raise unless parsed.success?
    klass = parsed.value.statements.body.first
    methods = klass.body.body.grep(Prism::DefNode)
    uses = Hash.new { |h, k| h[k] = [] }
    stores = {}
    methods.each do |method|
      next unless method.name == :initialize && !method.receiver
      body = method.body.body
      next unless body.one? && (assign = body.first).is_a?(Prism::InstanceVariableWriteNode)
      next unless assign.value.is_a?(Prism::LocalVariableReadNode)
      stores[assign.name] = "initialize.#{assign.value.name}"
    end
    methods.each do |method|
      next if method.receiver
      args = method.parameters&.requireds&.map(&:name) || []
      next unless method.body
      writes = {}
      method.body.breadth_first_search do |node|
        if node.is_a?(Prism::LocalVariableWriteNode)
          writes[node.name] = [writes[node.name], node.location.end_offset].compact.min
        end
        false
      end
      method.body.breadth_first_search do |node|
        if node.is_a?(Prism::CallNode) && !node.arguments && !node.block
          receiver = node.receiver
          key = case receiver
                when Prism::InstanceVariableReadNode then stores[receiver.name]
                when Prism::LocalVariableReadNode
                  if receiver.depth.zero? && args.include?(receiver.name) && receiver.location.start_offset < writes.fetch(receiver.name, Float::INFINITY)
                    "#{method.name}.#{receiver.name}"
                  end
                end
          uses[key] << { name: node.name.to_s, line: node.location.start_line } if key
        end
        false
      end
    end
    uses.transform_values do |calls|
      names = calls.map { _1[:name] }.uniq
      candidates = inventory.select { |_, row| (names - row.fetch("methods")).empty? }.keys
      { calls:, candidates: }
    end
  end

  def self.render(bindings, trace)
    raise unless bindings.dig("Restock", "initialize.customer", :candidates).sort == trace.fetch("examples").sort
    raise unless bindings.dig("Restock", "skus.order", :candidates).sort == trace.fetch("items").sort
    raise unless bindings.dig("Checkout", "initialize.customer", :candidates).sort == trace.fetch("examples").sort
    raise unless trace.fetch("rejected").values_at("candidate", "error", "association") == %w[Coupon ActiveRecord::RecordInvalid customer]
    raise unless trace.fetch("fallback") == true
    { "heading.customer" => "Customer", "latest.order" => "Order", "lines.order" => "Order" }.each do |arg, candidate|
      raise unless bindings.dig("ReceiptPrinter", arg, :candidates) == [candidate]
    end
    # The constructor of Checkout also feeds Order.where(customer: ...).
    # ReceiptPrinter#lines requires a priced order, not every dirty record.
    <<~RBS
      class ::Checkout
        @customer: ::Customer
        private def initialize: (::Customer) -> void
        def place: (::String, ::Integer, ::Money[::Integer]) -> ::Order
        def recent: () -> ::Order::_Filtered
        def largest: () -> ::Money[::Integer]?
        def skus: () -> ::Array[::String]
      end
      class ::Restock
        @customer: ::Customer | ::Coupon
        private def initialize: (::Customer | ::Coupon) -> void
        def shipped: () -> ::ActiveRecord::Relation
        def skus: (::Order | ::Customer) -> ::Array[::String?]
        def sold_out: () -> ::Array[::String]
      end
      class ::ReceiptPrinter
        def heading: (::Customer) -> ::String
        def lines: (::Order & ::ReceiptPrinter::_Priced) -> ::Array[::String]
        def latest: (::Order) -> ::Array[::String?]
      end
      interface ::ReceiptPrinter::_Priced
        def total: () -> ::Money[::Integer]
      end
      class ::Customer
        def email: () -> ::String?
        def line_items: () -> ::LineItem::_Items
      end
      interface ::Order::_Created
        def update!: (placed_at: ::Time, total: ::Money[::Integer] | 0) -> true?
      end
    RBS
  end

  def self.add(text, marker, extension)
    raise unless text.scan(marker).one?
    text.sub(marker, marker + extension)
  end

  def self.run(root)
    trace = JSON.parse(File.read("#{root}/consumer_trace.json"))
    bindings = trace.fetch("sources").transform_values do |site|
      source = File.binread(File.expand_path("../../test/fixture/shop/#{site.fetch('path')}", __dir__))
      raise unless Digest::SHA256.hexdigest(source) == site.fetch("sha256")
      scan(source, trace.fetch("inventory"))
    end
    files = %w[selected_models testing query_scopes].to_h { [_1, File.read("#{root}/#{_1}.rbs")] }
    models = add(files.fetch("selected_models"), "interface ::LineItem::_Items\n", <<~RBS)
      def where: (quantity: ::Integer) -> ::LineItem::_SQL
      def create!: (sku: ::String, quantity: ::Integer, unit_price: ::Money[::Integer]) -> ::LineItem
      def sum: (:unit_price) -> (::Money[::Integer] | 0)
    RBS
    tests = add(files.fetch("testing"), "interface ::Customer::_OrderCreation\n", <<~RBS)
      def where: (status: "shipped") -> ::ActiveRecord::Relation
               | (status: "paid") -> ::Order::_Filtered
      def maximum: (:total) -> ::Money[::Integer]?
    RBS
    tests = add(tests, "def create!: (total: ::Money[::Integer], placed_at: ::Time | ::ActiveSupport::TimeWithZone) -> ::Order\n",
                "    | (status: :pending, total: ::Money[::Integer]) -> (::Order & ::Order::_Created)\n")
    scopes = add(files.fetch("query_scopes"), 'def where: (status: "paid") -> ::Coupon::_Paid',
                 "\n    | (status: \"shipped\") -> ::ActiveRecord::Relation")
    { consumers: render(bindings, trace), consumer_models: models, consumer_testing: tests, consumer_scopes: scopes }.each do |name, text|
      File.write("#{root}/#{name}.rbs", text)
    end
    File.write("#{root}/consumers.json", JSON.pretty_generate({ bindings:, assumptions: [
      "Direct calls in the three unchanged shop files, before local reassignment",
      "Candidate set restricted to loaded application models with explicit public methods",
      "Checkout customer follows the Order.where association contract",
      "Receipt lines require an integer-backed Money total and loaded attributes",
      "Ordinary ungrouped SQLite calculations and no later overrides"
    ] }))
  end
end

Consumers.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__

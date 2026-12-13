# frozen_string_literal: true

# Check nominal key identity, direct payload preservation, conversion
# boundaries and compatibility with the previously checked query calls.
require_relative "../../lib/sigfactory/scarp_project"
require "tmpdir"
require "fileutils"

output = ARGV.fetch(0)
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers.rbs app/constructors.rbs key_models.rbs key_scopes.rbs conversions.rbs].each do |path|
    FileUtils.cp("#{output}/#{path}", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  cases = [
    ["[A] (A) -> A", "Order::Id[x].value"],
    ["[A] (A) -> A", "Customer::Id.new(x).value"],
    ["[A] (A) -> A", "Customer::Id.type.cast(Customer::Id[x]).value"],
    ["[A] (A) -> A", "Order::Id.type.serialize(Order::Id[x])"],
    ["(String) -> Integer?", "Customer::Id.type.cast(x)&.value"],
    ["(String) -> Integer", "Order::Id.type.deserialize(x).value"],
    ["(Integer) -> Order::Id[Integer]", "Order::Id.type.cast(x)"],
    ["(nil) -> nil", "Customer::Id.type.deserialize(x)"],
    ["(Integer) -> Integer", "Order.placed.where(customer_id: Customer::Id[x]).count"],
    ["(Customer) -> Array[String]", "LineItem.where(order_id: x.order_ids).pluck(:sku)"],
    ["(String) -> Integer", "Customer::Id[x].value"],
    ["(String) -> Integer", "Customer::Id.type.serialize(Customer::Id[x])"],
    ["(Integer) -> Customer::Id[Integer]", "Order::Id[x]"],
    ["(String) -> Integer", "Order::Id.type.cast(x).value"]
  ]
  bad = [
    "Customer::Id.type.cast(Order::Id[1])",
    "Order::Id.type.serialize(Customer::Id[1])",
    "Order.placed.where(customer_id: Order::Id[1])",
    'Order.placed.where(customer_id: Customer::Id["17"])',
    "Order.attribute(:customer_id, Order::Id.type)"
  ]
  File.write("#{dir}/sig/check.rbs", "class KeyCalls\n" + cases.map.with_index { |(sig, _), i| "  def call#{i}: #{sig}\n" }.join + "end\n")
  methods = cases.map.with_index { |(_, body), i| "  def call#{i}(x) = #{body}" }
  File.write("#{dir}/calls.rb", ["class KeyCalls", *methods, "end", *bad].join("\n"))
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files == ["calls.rb"]
  errors = project.diagnostics(untyped: true).map { |d, _| [d.line, d.id] }.sort
  expected = (12..14).map { [_1, "Ruby::MethodBodyTypeMismatch"] } +
             [[15, "Ruby::NoMethod"], [17, "Ruby::UnresolvedOverloading"], [18, "Ruby::UnresolvedOverloading"],
              [19, "Ruby::ArgumentTypeMismatch"], [20, "Ruby::ArgumentTypeMismatch"], [21, "Ruby::UnresolvedOverloading"]]
  raise errors.inspect unless errors == expected
  puts "The type checker accepted ten key paths and rejected nine invalid uses."
end

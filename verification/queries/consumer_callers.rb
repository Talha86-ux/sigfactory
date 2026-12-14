# frozen_string_literal: true

# Recheck all three real bodies and require a location-specific finding
# for the same missing customer that failed during the SQL conformance.
require "fileutils"
require "tmpdir"
require "json"
require_relative "../../lib/sigfactory/scarp_project"

root = ARGV.fetch(0)
trace = JSON.parse(File.read("#{root}/consumer_trace.json"))
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers app/constructors consumer_models consumer_scopes conversions concerns consumer_testing joined selections consumers].each do |path|
    FileUtils.cp("#{root}/#{path}.rbs", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "app", "test", "calls.rb"
    end
  STEEP
  files = trace.fetch("sources").values.map { _1.fetch("path") }
  files.each do |file|
    FileUtils.mkdir_p(File.dirname("#{dir}/#{file}"))
    FileUtils.cp(File.expand_path("../../test/fixture/shop/#{file}", __dir__), "#{dir}/#{file}")
  end
  File.write("#{dir}/calls.rb", <<~RUBY)
    Restock.new(Customer.new).skus(Order.new)
    Restock.new(Coupon.new).skus(Customer.new)
    Restock.new(GiftCoupon.new).shipped
    Checkout.new(Customer.new).place("sku", 1, Money.new(2))
    ReceiptPrinter.new.heading(Customer.new)
    Restock.new(LineItem.new)
    Restock.new(Coupon.new).skus(Coupon.new)
    Checkout.new(Coupon.new)
    Checkout.new(Customer.new).place("sku", 1, Money.new("bad"))
    ReceiptPrinter.new.heading(Order.new)
    ReceiptPrinter.new.latest(Customer.new)
  RUBY
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files.sort == (files + ["calls.rb"]).sort
  ds = project.diagnostics(untyped: true).map(&:first)
  errors = ds.map { |d| [d.path, d.line, d.id] }.sort
  path = trace.fetch("sources").fetch("ReceiptPrinter").fetch("path")
  line = trace.fetch("failure").fetch("line")
  expected = (6..11).map { ["calls.rb", _1, "Ruby::ArgumentTypeMismatch"] }
  raise errors.inspect unless errors == expected + [[path, line, "Ruby::NoMethod"]] + [[path, line + 1, "Sigfactory::UntypedCall"]] * 2
  finding = ds.find { _1.path == path && _1.line == line }
  raise unless finding.message.include?("nil") && finding.message.include?(trace.fetch("failure").fetch("method"))
  source = File.read("#{dir}/#{path}")
  File.write("#{dir}/#{path}", source.sub("order.customer.last_order", "order.customer&.last_order"))
  changed = Sigfactory::Project.open(dir)
  raise unless changed.checked_files.sort == project.checked_files.sort
  raise unless changed.diagnostics(untyped: true).map { |d, _| [d.path, d.line, d.id] }.sort == expected
  puts "Matched a live nil receiver, checked a guarded copy and rejected six incompatible consumer calls."
end

# frozen_string_literal: true

# Check the qualified literals at real call sites. Distinguish nullable
# projection elements from the independently nullable belongs_to reader.
require "tmpdir"
require "fileutils"
require_relative "../../lib/sigfactory/scarp_project"

root = ARGV.fetch(0)
code = ["class Probe"]
rbs = ["class Probe"]
wrong = []
check = lambda do |expr, type, valid|
  name = "probe_#{code.size}"
  rbs << "  def #{name}: () -> #{type}"
  code << "  def #{name} = #{expr}"
  wrong << [code.size, "Ruby::MethodBodyTypeMismatch"] unless valid
end
%w[joins left_joins left_outer_joins].each do |method|
  suffix = method == "joins" ? "" : "?"
  { "customer" => ["customers", "Customer::Id[Integer]", "name", "email", "String?"],
    "coupon" => ["coupons", "Integer", "code", "percent", "Integer#{suffix}"] }.each do |assoc, (table, key, text, other, other_type)|
    base = "Order.#{method}(:#{assoc}).pluck"
    id = "#{key}#{suffix}"
    str = "String#{suffix}"
    check.call(%Q{#{base}("#{table}.id")}, "Array[#{id}]", true)
    check.call(%Q{#{base}("#{table}.#{text}")}, "Array[#{str}]", true)
    check.call(%Q{#{base}("#{table}.#{other}")}, "Array[#{other_type}]", true)
    check.call(%Q{#{base}("orders.id", "#{table}.id")}, "Array[[Order::Id[Integer], #{id}]]", true)
    check.call(%Q{#{base}("#{table}.id", "#{table}.#{text}")}, "Array[[#{id}, #{str}]]", true)
    check.call(%Q{#{base}("#{table}.id")}, "Array[Order::Id[Integer]]", false)
    check.call(%Q{#{base}("#{table}.#{text}")}, "Array[String]", false) unless suffix.empty?
  end
  check.call(%Q{Order.#{method}(:customer).pluck("customers.email")}, "Array[String]", false)
  check.call("Order.#{method}(:customer).first!.customer", "Customer?", true)
  check.call("Order.#{method}(:customer).first!.customer", "Customer", false)
end
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers app/constructors selected_models query_scopes conversions concerns testing joined selections].each do |path|
    FileUtils.cp("#{root}/#{path}.rbs", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  File.write("#{dir}/sig/check.rbs", (rbs << "end").join("\n"))
  File.write("#{dir}/calls.rb", (code << "end").join("\n"))
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files == ["calls.rb"]
  diagnostics = project.diagnostics(untyped: true)
  actual = diagnostics.map { |d, _| [d.line, d.id] }.sort
  raise [(wrong - actual), diagnostics.first(3).map { |d,_| [d.line, d.message] }].inspect unless actual == wrong
  puts "Checked #{code.size - 2 - wrong.size} join results and rejected #{wrong.size} incompatible uses."
end

# frozen_string_literal: true

# Check both sides of each reader decision, including the unchanged
# named scope body. Reject adding scope-only methods to ordinary records.
require_relative "selections"
require_relative "../../lib/sigfactory/scarp_project"
require "fileutils"
require "tmpdir"

root = ARGV.fetch(0)
trace = JSON.parse(File.read("#{root}/selection_trace.json"))
source = File.binread(File.expand_path("../../test/fixture/shop/app/models/order.rb", __dir__))
lines = ["class Order", *Selections.annotate(source, trace).lines[trace.fetch("line") - 2, 3].map(&:chomp), "end", "class Probe", "def run"]
expected = []
trace.fetch("rows").each do |row|
  calls = row.fetch("path") + [row.fetch("op")]
  expr = calls.reduce("Order.placed") { |s, (method, arg)| "#{s}.#{method}#{arg ? "(:#{arg})" : ""}" }
  row.fetch("after").fetch("readers").each do |name, available|
    lines << "#{expr}.first!.#{name}#{name == 'total' && available ? '.cents' : ''}"
    expected << [lines.size, "Ruby::NoMethod"] unless available
  end
end
["Order.new.newest_first", "Order.placed.joins(:customer).select(:status).first!.total",
 "Order.placed.select(:total).reselect(:status).first!.total"].each do |call|
  lines << call
  expected << [lines.size, "Ruby::NoMethod"]
end
lines.concat(["end", "end"])
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers app/constructors selected_models query_scopes conversions concerns testing queries selections].each do |path|
    FileUtils.cp("#{root}/#{path}.rbs", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  File.write("#{dir}/sig/check.rbs", "class Probe\n  def run: () -> void\nend\n")
  File.write("#{dir}/calls.rb", lines.join("\n"))
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files == ["calls.rb"]
  diagnostics = project.diagnostics(untyped: true)
  errors = diagnostics.map { |d, _| [d.line, d.id] }.sort
  raise [(expected - errors), diagnostics.take(6).map { |d, _| [d.line, d.message] }].inspect unless errors == expected
  puts "Checked the placed extension and 48 reader decisions, including #{errors.size - 3} missing attributes."
end

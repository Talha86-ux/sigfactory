# frozen_string_literal: true

# Check every checked call, including the association proxy path.
require "json"
require "fileutils"
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

root = ARGV.fetch(0)
rows = JSON.parse(File.read("#{root}/query_conformance.json")).fetch("rows")
calls = []
failures = {}
rows.each do |row|
  next unless row["samples"]
  receiver = row.fetch("via") == "all" ? "Order" : "customer.orders"
  call = "#{receiver}.#{row.fetch('key').last}"
  row.fetch("samples").each { calls << "relation(#{call}(:#{_1.fetch('symbol')}))" }
  { "#{call}()" => "Ruby::InsufficientPositionalArguments",
    "#{call}(:missing_association)" => "Ruby::ArgumentTypeMismatch",
    "record(#{call}(:#{row.fetch('samples').first.fetch('symbol')}))" => "Ruby::ArgumentTypeMismatch" }.each do |text, error|
    calls << text
    failures[calls.size + 2] = error
  end
end
Dir.mktmpdir do |dir|
  Dir.mkdir("#{dir}/sig")
  %w[sig/readers app/constructors key_models query_scopes conversions concerns testing queries].each do |path|
    FileUtils.cp("#{root}/#{path}.rbs", "#{dir}/sig")
  end
  File.write("#{dir}/Steepfile", <<~STEEP)
    target :shop do
      disable_collection
      signature "sig"
      check "calls.rb"
    end
  STEEP
  File.write("#{dir}/sig/check.rbs", <<~RBS)
    class Probe
      def run: (Customer) -> void
      def relation: (ActiveRecord::Relation) -> void
      def record: (Order) -> void
    end
  RBS
  File.write("#{dir}/calls.rb", ["class Probe", "def run(customer)", *calls, "end", "end"].join("\n"))
  project = Sigfactory::Project.open(dir)
  raise unless project.checked_files == ["calls.rb"]
  errors = project.diagnostics(untyped: true).map { |d, _| [d.line, d.id] }.sort
  raise (errors - failures.to_a).take(8).inspect unless errors == failures.to_a
  puts "Checked #{calls.size - errors.size} query calls and rejected #{errors.size} mutations."
end

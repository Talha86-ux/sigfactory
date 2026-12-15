# frozen_string_literal: true

require_relative "../pipeline/chain"

directory = ARGV.fetch(0)
entries = JSON.parse(File.read(File.join(directory, "dependency_storage.json"))).fetch("verified")
signatures = %w[readers.rbs dependency_storage.rbs].map { File.read(File.join(directory, _1)) }.join("\n")
ruby = ["class ConstructorProbe"]
rbs = ["class ConstructorProbe"]
expected = []
entries.each do |row|
  owner = "::#{row.fetch('owner')}"
  counts = row.fetch("positionals").size
  row.fetch("readers", [row]).each do |reader|
    name = reader.fetch("reader")
    index = ruby.size
    arguments = Array.new(counts, ":other")
    arguments[reader.fetch("slot")] = "value"
    ruby << "  def preserved_#{index}(value) = #{owner}.new(#{arguments.join(', ')}).#{name}"
    rbs << "  def preserved_#{index}: [Value] (Value) -> Value"
    arguments[reader.fetch("slot")] = "42"
    ruby << "  def wrong_#{index} = #{owner}.new(#{arguments.join(', ')}).#{name}"
    rbs << "  def wrong_#{index}: () -> String"
    expected << [ruby.size, "Ruby::MethodBodyTypeMismatch"]
  end
end
rbs << "end"
ruby << "end"
unless entries.empty?
  diagnostics = Pipeline::Chain.measure({ "app/probe.rb" => ruby.join("\n") }, signatures + "\n" + rbs.join("\n"))[:diagnostics]
  actual = diagnostics.map { _1.values_at(:line, :id) }.sort
  raise "Unexpected constructor diagnostics #{diagnostics}" unless actual == expected
end
puts "#{expected.size} dependency constructor paths matched the type checker and rejected incompatible uses"

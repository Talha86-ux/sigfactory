# frozen_string_literal: true

# Measure every Ruby file in both directories targeted by the shop. Copy no
# application signatures, collection configuration or previous diagnostics.
require "digest"
require "fileutils"
require "json"
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

require_relative "../queries/scopes"
require_relative "../models/concerns"
require_relative "../queries/selections"

def measure(files, signatures, binding = nil, concerns = nil)
  Dir.mktmpdir do |root|
    File.write(File.join(root, "Steepfile"), <<~STEEP)
      target :shop do
        disable_collection
        signature "sig"
        check "app", "test"
      end
    STEEP
    files = files.dup
    concerns&.each do |row|
      path = row.fetch("path")
      files[path] = Concerns.annotate(files.fetch(path), row)
    end
    files.merge(signatures).each do |path, content|
      full = File.join(root, path)
      FileUtils.mkdir_p(File.dirname(full))
      File.binwrite(full, content)
    end
    project = Sigfactory::Project.open(root)
    Scopes.configure(project, binding) if binding
    Concerns.configure(project) if concerns
    raise "Incomplete file list" unless project.checked_files.sort == files.keys.sort
    diagnostics = project.diagnostics(untyped: true).map do |d, _|
      d.to_h.slice(:path, :line, :column, :severity, :id, :message)
    end
    { total: diagnostics.size, codes: diagnostics.map { _1[:id] }.tally.sort.to_h,
      severities: diagnostics.map { _1[:severity] }.tally, diagnostics: }
  end
end

output = ARGV.fetch(0)
shop = File.expand_path("../../test/fixture/shop", __dir__)
files = Dir.glob("{app,test}/**/*.rb", base: shop).sort.to_h { [_1, File.binread(File.join(shop, _1))] }
raise "Empty shop" if files.empty?
gems = { "sig/gems.rbs" => File.binread(File.join(output, "sig/readers.rbs")) }
combined = gems.merge("sig/app.rbs" => File.binread(File.join(output, "app/constructors.rbs")))
models = combined.merge("sig/models.rbs" => File.binread(File.join(output, "app/models.rbs")))
dsl = models.merge("sig/dsl.rbs" => File.binread(File.join(output, "app/dsl.rbs")))
scoped = models.merge("sig/scoped.rbs" => File.binread(File.join(output, "scoped.rbs")))
conversions = scoped.merge("sig/conversions.rbs" => File.binread(File.join(output, "conversions.rbs")))
keys = combined.merge(%w[key_models key_scopes conversions].to_h do |name|
  ["sig/#{name}.rbs", File.binread(File.join(output, "#{name}.rbs"))]
end)
concerns = keys.merge("sig/concerns.rbs" => File.binread(File.join(output, "concerns.rbs")))
testing = concerns.except("sig/key_scopes.rbs").merge(%w[testing test_scopes].to_h do |name|
  ["sig/#{name}.rbs", File.binread(File.join(output, "#{name}.rbs"))]
end)
queries = testing.except("sig/test_scopes.rbs").merge(%w[query_scopes queries].to_h do |name|
  ["sig/#{name}.rbs", File.binread(File.join(output, "#{name}.rbs"))]
end)
selected = queries.except("sig/key_models.rbs").merge(%w[selected_models selections].to_h do |name|
  ["sig/#{name}.rbs", File.binread(File.join(output, "#{name}.rbs"))]
end)
joined = selected.except("sig/queries.rbs").merge("sig/joined.rbs" => File.binread(File.join(output, "joined.rbs")))
consumers = joined.except("sig/selected_models.rbs", "sig/query_scopes.rbs", "sig/testing.rbs").merge(
  %w[consumer_models consumer_scopes consumer_testing consumers].to_h do |name|
    ["sig/#{name}.rbs", File.binread(File.join(output, "#{name}.rbs"))]
  end
)
trace = JSON.parse(File.read(File.join(output, "selection_trace.json")))
path = trace.fetch("app")
annotated = files.merge(path => Selections.annotate(files.fetch(path), trace))
modules = JSON.parse(File.read(File.join(output, "concerns.json"))).fetch("concerns")
bindings = JSON.parse(File.read(File.join(output, "scopes.json")))
report = { files: files.transform_values { Digest::SHA256.hexdigest(_1) },
           signatures: dsl.merge(conversions, concerns, testing, queries, selected, joined, consumers).transform_values { Digest::SHA256.hexdigest(_1) } }
{ core: {}, gems:, combined:, models:, dsl:, scoped:, conversions:, keys:, concerns:, testing:, queries:, selected:, joined:, consumers: }.each do |name, signatures|
  result = measure(%i[selected joined consumers].include?(name) ? annotated : files, signatures, %i[scoped conversions keys].include?(name) ? bindings : nil, %i[concerns testing queries selected joined consumers].include?(name) ? modules : nil)
  result[:inputs] = signatures.keys
  report[name] = result
  puts "#{name} on #{files.size} files: #{result.except(:diagnostics)}"
end
File.write(File.join(output, "diagnostics.json"), JSON.pretty_generate(report))

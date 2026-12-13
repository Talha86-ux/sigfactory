# frozen_string_literal: true

# Check actual callers against the generated fragment in an isolated Steep project.
require "json"
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

report = JSON.parse(File.read(ARGV.fetch(0)))
rack = report.fetch("gems").find { _1.fetch("name") == "rack" }
reader = rack.fetch("methods").find { _1["owner"] == "Rack" && _1["singleton"] && _1["name"] == "release" }

Dir.mktmpdir do |root|
  Dir.mkdir("#{root}/sig")
  File.write("#{root}/Steepfile", <<~STEEP)
    target :probe do
      disable_collection
      signature "sig"
      check "probe.rb"
    end
  STEEP
  File.write("#{root}/sig/generated.rbs", reader.fetch("rbs"))
  File.write("#{root}/probe.rb", <<~RUBY)
    Rack.release.upcase
    Rack.release(1)
    Rack.release.even?
    Rack.releaze
  RUBY
  project = Sigfactory::Project.open(root)
  raise unless project.checked_files == ["probe.rb"]

  results = project.diagnostics(untyped: true).map { |diagnostic, _| [diagnostic.path, diagnostic.line, diagnostic.id] }
  expected = [[2, "Ruby::UnexpectedPositionalArgument"], [3, "Ruby::NoMethod"], [4, "Ruby::NoMethod"]]
  raise results.inspect unless results.sort == expected.map { |line, id| ["probe.rb", line, id] }

  puts "The type checker accepted the valid call and rejected the extra argument, wrong result use and typo."
end

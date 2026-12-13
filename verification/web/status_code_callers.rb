# frozen_string_literal: true

# Check the callers in status_code_probe/ with Steep twice on the same files:
# once against the untyped signature sigfactory writes today, once against the
# contract. The contract must accept every positive line and refuse each
# negative line with the expected diagnostic; the untyped one refuses nothing
# and leaves the calls on its result unchecked.
# Both diagnostic lists go to the run folder, so the diff is on the record.
require "digest"
require "json"
require "tmpdir"
require_relative "../../lib/sigfactory/scarp_project"

directory = ARGV.fetch(0)
contract = File.read(File.join(directory, "status_code.rbs"))
evidence = JSON.parse(File.read(File.join(directory, "evidence.json")))
abort "Stale RBS" unless Digest::SHA256.hexdigest(contract) == evidence.fetch("rbs_sha256")

untyped = <<~RBS
  module Rack
    module Utils
      def self.status_code: (untyped) -> untyped
    end
  end
RBS
probe = File.join(__dir__, "status_code_probe")
files = %w[positive.rb negative.rb]
expected = [
  ["negative.rb", 2, "Ruby::ArgumentTypeMismatch"],
  ["negative.rb", 3, "Ruby::ArgumentTypeMismatch"],
  ["negative.rb", 4, "Ruby::ArgumentTypeMismatch"],
  ["negative.rb", 5, "Ruby::ArgumentTypeMismatch"],
  ["negative.rb", 6, "Ruby::NoMethod"],
]

def diagnostics(signature, probe, files)
  Dir.mktmpdir do |root|
    Dir.mkdir("#{root}/sig")
    File.write("#{root}/Steepfile", <<~STEEP)
      target :probe do
        disable_collection
        signature "sig"
        #{files.map { "check #{_1.inspect}" }.join("\n  ")}
      end
    STEEP
    File.write("#{root}/sig/rack.rbs", signature)
    files.each { File.write("#{root}/#{_1}", File.read(File.join(probe, _1))) }
    project = Sigfactory::Project.open(root)
    raise "Unexpected files #{project.checked_files}" unless project.checked_files.sort == files.sort

    project.diagnostics(untyped: true).map do |diagnostic, _|
      { "path" => diagnostic.path, "line" => diagnostic.line, "id" => diagnostic.id, "message" => diagnostic.message }
    end.sort_by { [_1["path"], _1["line"], _1["id"]] }
  end
end

before = diagnostics(untyped, probe, files)
after = diagnostics(contract, probe, files)
File.write(File.join(directory, "diagnostics.json"), JSON.pretty_generate("untyped" => before, "contract" => after) + "\n")

keys = after.map { [_1["path"], _1["line"], _1["id"]] }
unless keys.sort == expected.sort
  after.each { warn "#{_1['path']}:#{_1['line']} #{_1['id']} #{_1['message']}" }
  abort "Unexpected #{(keys - expected).size}, missing #{(expected - keys).size}"
end
# The untyped signature refuses nothing; it only reports the calls on its
# untyped result, which Steep cannot check.
abort "The untyped signature refused a call" unless before.all? { _1["id"] == "Sigfactory::UntypedCall" }

positives = File.readlines(File.join(probe, "positive.rb")).count { !_1.start_with?("#") && !_1.strip.empty? }
puts "The type checker accepted #{positives} positive calls and refused #{expected.size} negative calls; the untyped signature refused none and left #{before.size} calls unchecked."

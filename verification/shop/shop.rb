# frozen_string_literal: true

# Replay the pinned Rack reader in a fresh process with only RBS core types.
require_relative "../dependencies/inventory"
require "rbs/test"

def violations(text, call)
  _, _, declarations = RBS::Parser.parse_signature(text)
  mod, = declarations
  member, = mod.members
  raise "Wrong declaration" unless mod.name.to_s == "::Rack" && member.kind == :singleton && member.name == :release

  checker = RBS::Test::TypeCheck.new(self_class: Rack, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                     sample_size: 1, unchecked_classes: [])
  trace = RBS::Test::CallTrace.new(method_name: :release, method_call: call, block_calls: [], block_given: false)
  checker.method_call(:release, member.overloads.first.method_type, trace, errors: []).map(&:class)
end

cache = ARGV.fetch(0)
lock = File.read(File.expand_path("../../test/fixture/shop/Gemfile.lock", __dir__))
report = Inventory.report(lock, cache)
warn report[:summary].inspect
puts JSON.generate(report)
summary = report.fetch(:summary)
# The Bundler that BUNDLED WITH names counts as a toolchain row beside the 66 locked gems.
abort "Incomplete inventory" unless [summary[:gems] - summary[:toolchain], summary[:direct], summary[:unavailable], summary[:parse_errors]] == [66, 2, 0, 0]
rack = report[:gems].find { _1[:name] == "rack" }
reader = rack[:methods].find { _1[:owner] == "Rack" && _1[:singleton] && _1[:name] == "release" }
text = reader.fetch(:rbs)
raise "Unexpected Rack already loaded" if defined?(Rack)
Inventory.sources(File.join(cache, "#{rack.fetch(:id)}.gem")) do |path, entry|
  next unless path == "lib/rack/version.rb"
  source = entry.read
  # Only this audited fixture source is executed, even after a lock update.
  raise "Review new Rack source" unless Digest::SHA256.hexdigest(source) == "4a95b25ae4cafe2b9bdab472378e0de3ccb93cbf681fb698e6da40f61a13ec50"

  TOPLEVEL_BINDING.eval(source, path)
end
value = Rack.release
call = RBS::Test::ArgumentsReturn.return(arguments: [], value:)
raise unless value == "3.2.9" && violations(text, call).empty?
raise unless violations(text.sub("::String", "::Integer"), call) == [RBS::Test::Errors::ReturnTypeError]
begin
  Rack.release(1)
  raise "Unexpected success"
rescue ArgumentError => error
  rejected = RBS::Test::ArgumentsReturn.exception(arguments: [1], exception: error)
  raise unless violations(text, rejected) == [RBS::Test::Errors::ArgumentError]
  warn "Rack.release passed. Wrong return type and extra argument detected."
end

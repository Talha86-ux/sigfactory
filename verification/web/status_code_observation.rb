# frozen_string_literal: true

# Observe Rack::Utils.status_code in the shop's bundle. It checks that the
# loaded method sits in a file whose bytes match the checksum-verified
# archive, then records the live status table and the outcome of each call
# the Lean model predicts. It writes no signature; status_code_contract.rb
# does that from this record alone.
require "digest"
require "json"
require "rubygems/package"
require "stringio"
require "zlib"
require "rack"

cache, output = ARGV
abort "Usage: status_code_observation.rb CACHE OUTPUT" unless cache && output

spec = Gem.loaded_specs.fetch("rack")
archive = File.join(cache, "#{spec.full_name}.gem")
relative = "lib/rack/utils.rb"
archived = nil
Gem::Package.new(archive).contents # raises on a damaged archive
File.open(archive, "rb") do |io|
  Gem::Package::TarReader.new(io).each do |entry|
    next unless entry.full_name == "data.tar.gz"

    Zlib::GzipReader.wrap(StringIO.new(entry.read)) do |gz|
      Gem::Package::TarReader.new(gz).each { archived = _1.read if _1.full_name == relative }
    end
  end
end
abort "No #{relative} in #{archive}" unless archived

method = Rack::Utils.method(:status_code)
path, line = method.source_location
abort "Moved method" unless method.owner == Rack::Utils.singleton_class && path == File.join(spec.full_gem_path, relative)
installed = File.binread(path)
abort "Installed source differs from the archive" unless installed == archived

# The Lean model follows these lines of the archive. A change to them needs a new review.
lines = installed.lines[(line - 1)...(line + 14)]
abort "Unexpected method end" unless lines.last.strip == "end" && lines.first.strip == "def status_code(status)"

table = Rack::Utils::SYMBOL_TO_STATUS_CODE
obsolete = Rack::Utils.const_get(:OBSOLETE_SYMBOLS_TO_STATUS_CODES)

# Each call's outcome, in the words of the Lean model: value, deprecated, or argument_error.
def outcome(argument)
  warned = []
  original = $stderr
  $stderr = StringIO.new
  value = Rack::Utils.status_code(argument)
  warned = $stderr.string
  raise "Not an Integer: #{value.inspect}" unless value.is_a?(Integer)

  { "outcome" => warned.empty? ? "value" : "deprecated", "code" => value }
rescue ArgumentError => e
  { "outcome" => "argument_error", "message" => e.message }
ensure
  $stderr = original
end

witnesses = %i[nope not_a_status]
symbols = (table.keys + obsolete.keys + witnesses).map do |symbol|
  { "symbol" => symbol.to_s }.merge(outcome(symbol))
end
# Objects that answer to_i with an Integer, as the _ToI interface requires.
convertible = [404, -1, 4.7, "404", "abc", nil].map do |value|
  { "argument" => value.inspect, "to_i" => value.to_i }.merge(outcome(value))
end
refused = begin
  Rack::Utils.status_code(Object.new)
  "returned"
rescue NoMethodError
  "no_method_error"
end

record = {
  "gem" => spec.full_name,
  "archive_sha256" => Digest::SHA256.file(archive).hexdigest,
  "file" => relative,
  "line" => line,
  "file_sha256" => Digest::SHA256.hexdigest(installed),
  "method_sha256" => Digest::SHA256.hexdigest(lines.join),
  "owner" => "Rack::Utils",
  "singleton" => true,
  "parameters" => method.parameters.map { _1.map(&:to_s) },
  "table_frozen" => table.frozen?,
  "table" => table.map { |symbol, code| [symbol.to_s, code] },
  "obsolete" => obsolete.map { |symbol, code| [symbol.to_s, code] },
  "symbols" => symbols,
  "convertible" => convertible,
  "without_to_i" => refused,
}
File.write(output, JSON.pretty_generate(record) + "\n")
warn "Observed #{symbols.size} symbols and #{convertible.size} convertible arguments of Rack::Utils.status_code."

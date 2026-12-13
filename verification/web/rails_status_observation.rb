# frozen_string_literal: true

# Observe how Rails turns a status into a code, inside a booted copy of a
# target application (`bin/rails runner`). It checks that
# ActionDispatch::Response.rack_status_code and ActionController::Head#head
# sit in files whose bytes match the anchored actionpack archive, pins both
# method bodies by digest, and records the outcome of each status through
# rack_status_code and through a real `head` response. It writes no
# signature; rails_status_contract.rb does that from this record alone.
require "digest"
require "json"
require "rubygems/package"
require "stringio"
require "zlib"

cache, output = ARGV
abort "Usage: bin/rails runner rails_status_observation.rb CACHE OUTPUT" unless cache && output

spec = Gem.loaded_specs.fetch("actionpack")
archive = File.join(cache, "#{spec.full_name}.gem")
archived = {}
File.open(archive, "rb") do |io|
  Gem::Package::TarReader.new(io).each do |entry|
    next unless entry.full_name == "data.tar.gz"

    Zlib::GzipReader.wrap(StringIO.new(entry.read)) do |gz|
      Gem::Package::TarReader.new(gz).each { archived[_1.full_name] = _1.read if _1.file? }
    end
  end
end

# A method pinned by its file, its first line, and its lines up to the `end`
# at the def's own indentation.
def pinned(method, spec, archived)
  path, line = method.source_location
  relative = path.delete_prefix("#{spec.full_gem_path}/")
  raise "#{method} is not in #{spec.full_name}" if relative == path

  installed = File.binread(path)
  raise "Installed #{relative} differs from the archive" unless installed == archived[relative]

  lines = installed.lines.drop(line - 1)
  indent = lines.first[/\A */]
  body = lines.take(lines.index { _1.start_with?("#{indent}end") } + 1)
  { "file" => relative, "line" => line, "method_sha256" => Digest::SHA256.hexdigest(body.join), "lines" => body.size }
end

table = Rack::Utils::SYMBOL_TO_STATUS_CODE
obsolete = Rack::Utils.const_get(:OBSOLETE_SYMBOLS_TO_STATUS_CODES)

def outcome
  original = $stderr
  $stderr = StringIO.new
  value = yield
  warned = $stderr.string
  raise "Not an Integer: #{value.inspect}" unless value.is_a?(Integer)

  { "outcome" => warned.empty? ? "value" : "deprecated", "code" => value }
rescue ArgumentError => e
  { "outcome" => "argument_error", "message" => e.message }
ensure
  $stderr = original
end

# A real response from `head`, through the controller stack the app uses.
probe = Class.new(ActionController::Base) do
  def show = head(request.env.fetch("probe.status"))
end
head_code = lambda do |status|
  outcome { probe.action(:show).call(Rack::MockRequest.env_for("/", "probe.status" => status)).first }
end

names = table.keys + obsolete.keys + %i[nope not_a_status]
symbols = names.map do |symbol|
  { "symbol" => symbol.to_s,
    "rack_status_code" => outcome { ActionDispatch::Response.rack_status_code(symbol) },
    "head" => head_code.call(symbol) }
end
convertible = [404, "404", nil].map do |value|
  { "argument" => value.inspect, "to_i" => value.to_i,
    "rack_status_code" => outcome { ActionDispatch::Response.rack_status_code(value) },
    "head" => head_code.call(value) }
end

record = {
  "rails" => Rails.version,
  "gem" => spec.full_name,
  "archive_sha256" => Digest::SHA256.file(archive).hexdigest,
  "rack" => Gem.loaded_specs.fetch("rack").full_name,
  "unprocessable_content" => ActionDispatch::Constants::UNPROCESSABLE_CONTENT.to_s,
  "rack_status_code" => pinned(ActionDispatch::Response.method(:rack_status_code), spec, archived),
  "head" => pinned(ActionController::Head.instance_method(:head), spec, archived),
  "table" => table.map { |symbol, code| [symbol.to_s, code] },
  "obsolete" => obsolete.map { |symbol, code| [symbol.to_s, code] },
  "symbols" => symbols,
  "convertible" => convertible,
}
File.write(output, JSON.pretty_generate(record) + "\n")
warn "Observed #{symbols.size} symbols and #{convertible.size} convertible arguments through rack_status_code and head."

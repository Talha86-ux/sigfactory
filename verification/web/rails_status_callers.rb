# frozen_string_literal: true

# Check a target application's own files with scarp twice: once with the
# RBS collection as it is, where `head` and `rack_status_code` take
# `untyped`, and once with those two declarations replaced by the contract.
# Both runs check the same files: the application's `app` and `lib` and one
# probe controller with a correct and a wrong call. The application's own
# diagnostics must not change, and the contract must refuse each wrong call.
#
# It works on two copies of the prepared application copy (sigfactory init
# done, collection installed), so neither the target nor that copy changes.
require "fileutils"
require "json"
require "open3"

app, dir = ARGV
abort "Usage: rails_status_callers.rb PREPARED_APP_COPY RUN_DIR" unless app && dir && File.exist?(File.join(dir, "rails_status.rbs"))

contract = File.read(File.join(dir, "rails_status.rbs"))
probe = File.read(File.join(__dir__, "rails_status_probe.rb"))
# Each line of the probe that the contract must refuse, with the code.
expected = [
  [7, "Ruby::ArgumentTypeMismatch"],
  [8, "Ruby::ArgumentTypeMismatch"],
  [9, "Ruby::ArgumentTypeMismatch"],
  [10, "Ruby::ArgumentTypeMismatch"],
]
# The untyped declarations of the collection, by the name of the method.
declarations = {
  "head" => "    def head: (untyped status, ?untyped? options) -> true\n",
  "rack_status_code" => "    def self.rack_status_code: (untyped status) -> untyped\n",
}

def run(root)
  env = { "BUNDLE_GEMFILE" => File.join(root, "Gemfile") }
  out, status = Open3.capture2e(env, "bundle", "exec", "scarp", "check", "--format=json", "--output=#{root}/scarp.json", chdir: root)
  raise "scarp failed in #{root}: #{out}" unless File.exist?("#{root}/scarp.json") && [0, 1].include?(status.exitstatus)

  files = JSON.parse(File.read("#{root}/scarp.json")).fetch("files")
  diagnostics = files.flat_map do |file|
    file.fetch("diagnostics").map do |d|
      { "path" => file.fetch("path"), "line" => d.dig("start", "line"), "code" => d.fetch("code"),
        "severity" => d.fetch("severity"), "message" => d.fetch("message").lines.first.chomp }
    end
  end
  # Signature files carry no stats.
  stats = files.each_with_object(Hash.new(0)) { |file, sum| file.fetch("stats", {}).each { sum[_1] += _2 } }
  [diagnostics.sort_by { [_1["path"], _1["line"].to_i, _1["code"]] }, stats, files.size]
end

results = %w[untyped contract].to_h do |side|
  root = File.join(dir, side)
  FileUtils.rm_rf(root)
  FileUtils.mkdir_p(root)
  # The app's files and its prepared collection; logs, storage, and temporary files stay out.
  Dir.children(app).reject { %w[log tmp storage node_modules .git].include?(_1) }.each { FileUtils.cp_r(File.join(app, _1), root) }
  File.write(File.join(root, "app/controllers/rails_status_probe.rb"), probe)
  if side == "contract"
    path = File.join(root, ".gem_rbs_collection/actionpack/8.1/actionpack-generated.rbs")
    text = File.read(path)
    # Replace each declaration in place: a new signature file changes the
    # order the checker loads declarations in, and with it the numbering of
    # type variables and the order of union members in unrelated messages.
    declarations.each do |name, line|
      raise "No single #{name} declaration in the collection" unless text.scan(line).one?

      replacement = contract.lines.find { _1.match?(/def (self\.)?#{name}:/) } or raise "No #{name} in the contract"
      text = text.sub(line) { "  #{replacement}" }
    end
    File.write(path, text)
  end
  [side, run(root)]
end

untyped, contract_run = results.values_at("untyped", "contract")
File.write(File.join(dir, "diagnostics.json"), JSON.pretty_generate(
  "untyped" => { "files" => untyped[2], "stats" => untyped[1], "diagnostics" => untyped[0] },
  "contract" => { "files" => contract_run[2], "stats" => contract_run[1], "diagnostics" => contract_run[0] },
) + "\n")

# The contract's long union changes the order the checker meets types in,
# and with it the numbering of type variables and the order of union
# members in unrelated messages (measured on Writebook: 6 of its
# diagnostics, deterministic on each side). Compare the application's own
# diagnostics with those two normalized, and count the raw differences.
def normalized(diagnostic)
  message = diagnostic["message"].gsub(/T\(\d+\)/, "T(_)")
  message = message.gsub(/\(([^()]* \| [^()]*)\)/) { "(#{Regexp.last_match(1).split(' | ').sort.join(' | ')})" }
  diagnostic.merge("message" => message)
end
own = ->(list) { list.reject { _1["path"] == "app/controllers/rails_status_probe.rb" } }
raw = own.call(contract_run[0]) - own.call(untyped[0])
unless own.call(untyped[0]).map { normalized(_1) }.sort_by(&:to_s) == own.call(contract_run[0]).map { normalized(_1) }.sort_by(&:to_s)
  abort "The contract changed the application's own diagnostics"
end

probe_of = ->(list) { list.select { _1["path"] == "app/controllers/rails_status_probe.rb" && _1["severity"] == "error" }.map { [_1["line"], _1["code"]] } }
abort "The untyped collection refused a probe call: #{probe_of.call(untyped[0])}" unless probe_of.call(untyped[0]).empty?
unless probe_of.call(contract_run[0]).sort == expected.sort
  abort "Expected the probe refusals #{expected}, got #{probe_of.call(contract_run[0])}"
end

puts "Checked #{contract_run[2]} files: the application's #{own.call(contract_run[0]).size} diagnostics did not change (#{raw.size} differ only in type variable numbers or union order); " \
     "the contract refused #{expected.size} wrong probe calls. Typed calls #{untyped[1]['typed_calls']} -> #{contract_run[1]['typed_calls']}, " \
     "untyped calls #{untyped[1]['untyped_calls']} -> #{contract_run[1]['untyped_calls']}."

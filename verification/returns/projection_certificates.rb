# frozen_string_literal: true

# Relate the slots recovered from the booted Ruby methods to a fresh parse
# of the emitted RBS. Only natural numbers enter the generated Lean source.
require "digest"
require "json"
require "rbs"

module ProjectionCertificates
  def self.selection(method)
    arguments = method.type.required_positionals.map { _1.type.to_s }
    unless arguments.count("T") == 1 && (arguments - %w[top T]).empty? &&
           method.to_s == "[T] (#{arguments.join(', ')}) -> T"
      raise "Unsupported projection signature #{method}"
    end
    [arguments.size, arguments.index("T")]
  end

  def self.rows(runtime, evidence, text)
    observed = runtime.fetch("projections").to_h { [_1.fetch("key"), _1] }
    parsed = {}
    RBS::Parser.parse_signature(text).last.each do |decl|
      decl.members.each do |member|
        key = [decl.name.to_s.delete_prefix("::"), member.kind == :singleton, member.name.to_s]
        raise "Ambiguous signature" if parsed.key?(key) || !member.overloads.one?
        parsed[key] = member.overloads.first.method_type
      end
    end
    rows = evidence.fetch("emitted").filter_map.with_index do |entry, index|
      key = entry.fetch("key")
      method = parsed.delete(key.last(3)) { raise "Missing signature" }
      next if entry.fetch("evidence")["tuple"] || entry.fetch("evidence")["record"] || entry.fetch("evidence")["indexed"]
      next if method.type_params.empty? && !entry.fetch("evidence").key?("projection")

      body = observed.fetch(key)
      arity, slot = selection(method)
      [index, body.fetch("arity"), body.fetch("slot"), arity, slot]
    end
    raise "Incomplete projection check" unless parsed.empty? && rows.size == evidence.fetch("summary").fetch("projected_returns")
    rows
  end

  def self.render(rows)
    proofs = rows.map do |row|
      raise "Expected natural numbers" unless row.size == 5 && row.all? { _1.is_a?(Integer) && _1 >= 0 }
      index, n, i, m, j = row
      "theorem entry_#{index} : Valid ⟨#{n}, #{i}⟩ ⟨#{m}, #{j}⟩ := (correct _ _).mp (by decide)"
    end
    (["import Projection", "open Sigfactory.Projection", ""] + proofs).join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  dir = ARGV.fetch(0)
  evidence = JSON.parse(File.read(File.join(dir, "sig/evidence.json")))
  runtime = File.binread(File.join(dir, "runtime.json"))
  text = File.binread(File.join(dir, "sig/readers.rbs"))
  abort "Stale runtime" unless Digest::SHA256.hexdigest(runtime) == evidence.fetch("runtime_sha256")
  abort "Stale RBS" unless Digest::SHA256.hexdigest(text) == evidence.fetch("rbs_sha256")
  rows = ProjectionCertificates.rows(JSON.parse(runtime), evidence, text)
  abort "No projections found" if rows.empty?
  File.write(File.join(dir, "Certificates.lean"), ProjectionCertificates.render(rows))
  puts "Prepared #{rows.size} certificates for the emitted argument projections."
end

# frozen_string_literal: true

require "digest"
require "json"

module DependencyEntrypoints
  PATH = %r{\Alib/([a-zA-Z_][\w-]*(?:/[a-zA-Z_][\w-]*)*)\.rb\z}
  UNMATCHED = "no unique active definition with matching source"

  def self.read(directory)
    report = JSON.parse(File.binread(File.join(directory, "coverage.json")))
    expected = report.fetch("inputs")
    input = { runtime: "runtime.json", evidence: "sig/evidence.json", selected: "source.json" }.to_h do |name, relative|
      bytes = File.binread(File.join(directory, relative))
      raise "Entry-point inputs describe different runs" unless Digest::SHA256.hexdigest(bytes) == expected.fetch(name.to_s)
      [name, JSON.parse(bytes)]
    end
    render(input.fetch(:runtime), input.fetch(:evidence), input.fetch(:selected))
  end

  def self.loaded_sources(runtime)
    paths = Hash.new { |hash, name| hash[name] = {} }
    runtime.fetch("scope").fetch("loaded_features", {}).each do |name, files|
      files.each { paths[name][_1] = true }
    end
    runtime.fetch("observed").each do |method|
      paths[method.fetch("gem")][method.fetch("path")] = true
    end
    paths
  end

  def self.storage(runtime, selected, loaded)
    records = selected.fetch("gems").flat_map do |gem|
      gem.fetch("stored", []).map { |row| [gem.fetch("name"), *row.values_at("path", "owner", "constructor", "sha256")] }
    end.to_h { [_1, true] }
    withheld = Hash.new(0)
    unresolved = runtime.fetch("stored", []).select { _1["rejection"] == "no active class" }
    eligible = unresolved.filter_map do |row|
      name, path, owner, constructor, sha256 = row.values_at("gem", "path", "owner", "constructor", "sha256")
      raise "Unknown storage candidate in the conformance evidence" unless records[[name, path, owner, constructor, sha256]]
      entry = path[PATH, 1]
      if !entry
        withheld["no Ruby entry path"] += 1
        next
      elsif loaded[name][path]
        withheld["source file already observed"] += 1
        next
      end
      { name:, path:, entry:, owner:, constructor:, sha256: }
    end
    suggestions = eligible.group_by { _1.values_at(:name, :path, :entry) }.map do |(name, path, entry), rows|
      { name:, path:, entry:, candidates: rows.size, classes: rows.map { _1.slice(:owner, :constructor, :sha256) }.sort_by { _1.fetch(:owner) } }
    end.sort_by { [-_1.fetch(:candidates), _1.fetch(:name), _1.fetch(:path)] }
    { unresolved: unresolved.size, withheld: withheld.sort.to_h, suggestions: }
  end

  def self.render(runtime, evidence, selected)
    records = selected.fetch("gems").flat_map do |gem|
      gem.fetch("methods").filter_map do |method|
        [gem.fetch("name"), *method.values_at("path", "owner", "singleton", "name")] if method["evidence"]
      end
    end.to_h { [_1, true] }
    loaded = loaded_sources(runtime)
    observed = runtime.fetch("observed").select { _1.fetch("active") }.to_h do |method|
      [method.values_at("owner", "singleton", "name"), true]
    end
    candidates = Hash.new { |hash, key| hash[key] = [] }
    withheld = Hash.new(0)
    unmatched = 0
    evidence.fetch("rejected").each do |row|
      next unless row.fetch("reason") == UNMATCHED
      unmatched += 1
      key = row.fetch("key")
      raise "Unknown source candidate in the conformance evidence" unless records[key]
      name, path, owner, singleton, method = key
      entry = path[PATH, 1]
      if !entry
        withheld["no Ruby entry path"] += 1
      elsif observed[key.last(3)]
        withheld["same method already observed"] += 1
      elsif loaded[name][path]
        withheld["source file already observed"] += 1
      else
        candidates[[name, path, entry]] << { owner:, singleton:, method: }
      end
    end
    suggestions = candidates.map do |(name, path, entry), methods|
      { name:, path:, entry:, candidates: methods.size, methods: methods.sort_by { _1.values_at(:owner, :method) } }
    end.sort_by { [-_1.fetch(:candidates), _1.fetch(:name), _1.fetch(:path)] }
    result = { plan: runtime.fetch("scope").fetch("entries"), unmatched:, suggestions:, withheld: withheld.sort.to_h }
    result[:storage] = storage(runtime, selected, loaded) if runtime.key?("stored")
    result
  end

  def self.certificate(report)
    candidates = report.fetch(:suggestions).sum { _1.fetch(:candidates) }
    suppressed = report.fetch(:withheld).values.sum
    proof = [
      "import DependencyCoverage",
      "open Sigfactory.DependencyCoverage",
      "theorem entrypoint_outcomes_accounted_for : #{candidates} + #{suppressed} = #{report.fetch(:unmatched)} := by decide"
    ]
    if (stored = report[:storage])
      candidates = stored.fetch(:suggestions).sum { _1.fetch(:candidates) }
      suppressed = stored.fetch(:withheld).values.sum
      proof << "theorem storage_entrypoints_accounted_for : #{candidates} + #{suppressed} = #{stored.fetch(:unresolved)} := by decide"
    end
    proof.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  output, proof = ARGV
  report = DependencyEntrypoints.read(output)
  File.write(proof, DependencyEntrypoints.certificate(report)) if proof
  puts JSON.pretty_generate(report)
end

# frozen_string_literal: true

# Observe an explicit set of installed dependencies without booting the app.
require "json"
require_relative "dependency_observation"
require_relative "../returns/projection_conformance"
require_relative "../returns/indexed_conformance"
require_relative "../returns/literal_conformance"
require_relative "../returns/branch_conformance"
require_relative "../returns/dependency_tuple_conformance"
require_relative "../returns/dependency_storage_conformance"
require_relative "dependency_native_sqlite"
require_relative "dependency_native_prism"

module IsolatedDependency
  def self.conformance_kind(evidence)
    return unless evidence
    return :projections if evidence.key?("projection")
    return :indices if evidence["indexed"]
    return :receiver_returns if evidence["receiver"]
    return :branches if evidence["branches"]
    return :tuples if evidence["tuple"]
    return :records if evidence["record"]
    return :literals if !evidence["constant"] && BranchReturns::TYPES.value?(evidence.fetch("type", nil))
    nil
  end

  def self.versions(gems, names)
    locked = gems.to_h { [_1.fetch("name"), _1] }
    pending = names.map { Gem.loaded_specs.fetch(_1) }
    seen = {}
    until pending.empty?
      dependency = pending.pop
      next if seen[dependency.name]
      row = locked.fetch(dependency.name)
      raise "Wrong version of #{dependency.name}" unless row.fetch("id") == dependency.full_name && row["sha256"]
      seen[dependency.name] = dependency.full_name
      pending.concat(dependency.runtime_dependencies.map { Gem.loaded_specs.fetch(_1.name) })
    end
    seen
  end

  def self.entry_files(name, entries)
    raise "Supply a list of entry points for #{name}" unless entries.is_a?(Array)
    return [] if entries.empty?
    spec = Gem.loaded_specs.fetch(name)
    root = File.realpath(File.join(spec.full_gem_path, "lib"))
    entries.map do |entry|
      raise "Unexpected entry point" unless entry.is_a?(String) &&
        entry.match?(/\A[a-zA-Z_][\w-]*(?:\/[a-zA-Z_][\w-]*)*\z/)
      path = File.realpath(File.join(root, "#{entry}.rb"))
      raise "Entry point outside the installed gem" unless path.start_with?(root + "/") && File.file?(path)
      path
    end
  end

  def self.loaded_features(names)
    names.sort.to_h do |name|
      root = Gem.loaded_specs.fetch(name).full_gem_path + "/"
      files = $LOADED_FEATURES.filter_map { _1.delete_prefix(root) if _1.start_with?(root) }
      [name, files.uniq.sort]
    end
  end

  def self.transitive_loads(roots, before, after)
    after.except(*roots).filter_map do |name, features|
      added = (features - before.fetch(name, [])).select { _1.end_with?(".rb") }
      [name, added] if added.any?
    end.to_h
  end

  def self.select(gem)
    methods = gem.fetch("methods").map do |method|
      kind = conformance_kind(method["evidence"])
      if kind
        method.merge("evidence" => method.fetch("evidence").merge("isolated_conformance" => kind.to_s))
      else
        method.reject { |field, _| %w[evidence rbs].include?(field) }
      end
    end
    gem.merge("methods" => methods)
  end

  def self.conformance(key, evidence, scopes)
    case evidence.fetch("isolated_conformance")
    when "projections" then ProjectionConformance.verify(key, evidence, scopes)
    when "indices" then IndexedConformance.verify(key, evidence, scopes)
    when "literals" then LiteralConformance.verify(key, evidence, scopes)
    when "receiver_returns" then ReceiverConformance.verify(key, evidence, scopes)
    when "branches" then BranchConformance.verify(key, evidence, scopes)
    when "tuples", "records" then DependencyTupleConformance.verify(key, evidence, scopes)
    else raise "Unknown isolated conformance"
    end
  end

  def self.run(input, output, plan, activation: nil)
    bytes = File.binread(input)
    inventory = JSON.parse(bytes)
    gems = inventory.fetch("gems")
    raise "Supply an object mapping gem names to entry points" unless plan.is_a?(Hash) && !plan.empty?
    verified = versions(gems, plan.keys)
    paths = plan.flat_map { |name, entries| entry_files(name, entries) }
    raise "Supply at least one entry point in the conformance plan" if paths.empty?
    before = loaded_features(verified.keys)
    paths.each { require _1 }
    after = loaded_features(verified.keys)
    transitive = transitive_loads(plan.keys, before, after)
    selected = (plan.keys + transitive.keys).map { |name| select(gems.find { _1.fetch("name") == name }) }
    scope = { entries: plan, versions: verified, loaded_features: after, transitive_loads: transitive,
      parent_inventory_sha256: Digest::SHA256.hexdigest(bytes) }
    if activation
      scope[:activation] = activation
      scope[:conformance_tools] = { prism: Prism::VERSION, rbs: RBS::VERSION }
    end
    source_inventory = inventory.slice("lock", "ruby", "prism", "rbs").merge(
      "gems" => selected, "isolation" => scope
    )
    source_bytes = JSON.generate(source_inventory)
    observed, unattributed, parents, owners, scopes = DependencyObservation.snapshot(selected)
    observed = observed.map { _1.transform_keys(&:to_s) }
    runtime = observed.group_by { DependencyObservation.key(_1) }
    methods = selected.flat_map { |gem| gem.fetch("methods").map { _1.merge("gem" => gem.fetch("name")) } }
    source = methods.group_by { DependencyObservation.key(_1) }
    common = (source.keys & runtime.keys).select { |key| source[key].one? && runtime[key].one? }
    readers = DependencyObservation.audit_readers(source, runtime, common, parents)
    readers[:gaps] = DependencyObservation.dispatch_gaps(readers, source, scopes)
    named = scopes.invert
    observations = %w[projections indices literals receiver_returns branches tuples records].to_h { [_1, []] }
    readers.fetch(:matched).each do |key|
      evidence = source.fetch(key).first.fetch("evidence")
      observations.fetch(evidence.fetch("isolated_conformance")) << conformance(key, evidence, named)
    end
    summary = { gems: selected.size, candidates: methods.size, inferred: methods.count { _1["evidence"] }, observed: observed.size,
                matched: readers.fetch(:matched).size, unattributed:,
                conformances: observations.values.flatten.sum { _1.fetch(:cases) } }
    stored = DependencyStorageConformance.verify(selected, named, scopes)
    snapshot = { inventory_sha256: Digest::SHA256.hexdigest(source_bytes), lock: inventory.fetch("lock"), scope:,
                 summary:, owners:, readers:, observed:, stored:, **observations }
    if activation && (sqlite = selected.find { _1.fetch("name") == "sqlite3" }) && sqlite["native_sqlite"]
      snapshot[:native_sqlite] = DependencyNativeSQLite.observe(sqlite)
    end
    if activation && (prism = selected.find { _1.fetch("name") == "prism" }) && prism["native_prism"]
      snapshot[:native_prism] = DependencyNativePrism.observe(prism.fetch("native_prism"))
    end
    Dir.mkdir(output)
    File.binwrite(File.join(output, "source.json"), source_bytes)
    File.write(File.join(output, "runtime.json"), JSON.generate(snapshot))
    puts summary.inspect
  end
end

if $PROGRAM_NAME == __FILE__
  input, output, target, *entries = ARGV
  plan = target == "--plan" ? JSON.parse(File.read(entries.fetch(0))) : { target => entries }
  IsolatedDependency.run(input, output, plan)
end

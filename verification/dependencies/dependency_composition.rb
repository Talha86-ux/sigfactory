# frozen_string_literal: true

require "digest"
require "json"
require "rbs"
require "stringio"
require_relative "dependency_coverage"
require_relative "inventory"

module DependencyComposition
  def self.bundle(directory, lock, cache)
    source, runtime, evidence, signatures = %w[source.json runtime.json sig/evidence.json sig/readers.rbs].map do |path|
      File.binread(File.join(directory, path))
    end
    hashes = { source: Digest::SHA256.hexdigest(source), runtime: Digest::SHA256.hexdigest(runtime),
      evidence: Digest::SHA256.hexdigest(evidence), signatures: Digest::SHA256.hexdigest(signatures) }
    inventory, boot, proof = [source, runtime, evidence].map { JSON.parse(_1) }
    expected_lock = Digest::SHA256.hexdigest(lock)
    unless [inventory, boot].all? { _1.fetch("lock") == expected_lock }
      raise "Dependency signatures belong to a different Gemfile.lock"
    end
    unless proof.values_at("inventory_sha256", "runtime_sha256", "rbs_sha256") == hashes.values_at(:source, :runtime, :signatures) &&
      boot.fetch("inventory_sha256") == hashes.fetch(:source) && inventory.fetch("isolation") == boot.fetch("scope")
      raise "Dependency signature evidence does not match its conformance"
    end
    scope = boot.fetch("scope")
    raise "Expected an archive-verified dependency conformance" unless scope["activation"]
    packages = Inventory.packages(lock, cache).to_h { [_1.fetch(:name), _1] }
    scope.fetch("versions").each do |name, id|
      recorded = scope.fetch("activation").fetch(name)
      actual = packages.fetch(name)
      unless recorded.fetch("id") == id && actual.values_at(:id, :sha256) == [id, recorded.fetch("digest")]
        raise "Dependency conformance used a different archive for #{name}"
      end
    end
    methods = DependencyCoverage.rbs_members(signatures)
    expected = proof.fetch("emitted").map { _1.fetch("key").last(3) }
    raise "Dependency declarations are inconsistent with the evidence" unless methods.keys.tally == expected.tally
    provenance = { input_sha256: hashes, lock: expected_lock, packages: scope.fetch("versions").size }
    if boot.key?("stored")
      stored, proof, evidence = DependencyStorageEnvironment.read(directory, boot, signatures)
      signatures += "\n" + stored
      provenance[:stored] = { classes: proof.fetch(:verified).size, unresolved: proof.fetch(:rejected).size,
        method_members: self.methods(declarations(stored)).size }
      hashes[:stored_signatures] = Digest::SHA256.hexdigest(stored)
      hashes[:stored_evidence] = Digest::SHA256.hexdigest(evidence)
    end
    if boot.key?("native_sqlite")
      native = DependencyNativeSQLite.read(directory, inventory, boot)
      signatures += "\n" + native
      hashes[:native_sqlite_signatures] = Digest::SHA256.hexdigest(native)
      provenance[:native_sqlite] = { method_members: self.methods(declarations(native)).size,
        binary: boot.dig("native_sqlite", "binary"), unresolved: boot.dig("native_sqlite", "unresolved") }
      prepare = DependencyNativeSQLite.read_prepare(directory, inventory, boot)
      if !prepare.empty?
        signatures += "\n" + prepare
        hashes[:sqlite_prepare_signatures] = Digest::SHA256.hexdigest(prepare)
        provenance[:sqlite_prepare] = boot.dig("native_sqlite", "prepare")
      end
      cursor = DependencySQLiteCursor.read(directory, inventory, boot)
      unless cursor.empty?
        signatures += "\n" + cursor
        hashes[:sqlite_cursor_signatures] = Digest::SHA256.hexdigest(cursor)
        provenance[:sqlite_cursor] = boot.dig("native_sqlite", "cursor")
      end
    end
    if boot.key?("native_prism")
      native = DependencyNativePrism.read(directory, inventory, boot)
      signatures += "\n" + native
      hashes[:native_prism_signatures] = Digest::SHA256.hexdigest(native)
      provenance[:native_prism] = { method_members: self.methods(declarations(native)).size,
        binary: boot.dig("native_prism", "binary"), unresolved: boot.dig("native_prism", "unresolved") }
      nodes, fields = DependencyPrismNodes.read(directory, inventory, boot)
      unless nodes.empty?
        signatures += "\n" + nodes
        hashes[:prism_node_signatures] = Digest::SHA256.hexdigest(nodes)
        provenance[:prism_nodes] = { fields: fields.size, observations: boot.dig("native_prism", "nodes") }
      end
    end
    [signatures, provenance, boot.fetch("observed")]
  end

  def self.declarations(text)
    _, directives, declarations = RBS::Parser.parse_signature(text)
    raise "Unexpected directives in generated signatures" unless directives.empty?
    declarations
  end

  def self.methods(declarations, namespace = "", result = {})
    declarations.each do |declaration|
      next unless declaration.is_a?(RBS::AST::Declarations::Class) || declaration.is_a?(RBS::AST::Declarations::Module)
      owner = owner_name(declaration, namespace)
      visibility = :public
      declaration.members.each do |member|
        case member
        when RBS::AST::Members::Private then visibility = :private
        when RBS::AST::Members::Public then visibility = :public
        when RBS::AST::Members::MethodDefinition
          key = [owner, member.kind, member.name.to_s]
          overloads = member.overloads.map { [_1.method_type.to_s, _1.annotations.map(&:string)] }
          result[key] ||= []
          result[key] << [member.visibility || visibility, member.overloading, member.annotations.map(&:string), overloads]
        when RBS::AST::Members::AttrReader
          key = [owner, member.kind, member.name.to_s]
          result[key] ||= []
          result[key] << [member.visibility || visibility, :attr_reader, member.annotations.map(&:string),
            member.type.to_s, member.ivar_name]
        end
      end
      methods(declaration.members, owner, result)
    end
    result
  end

  def self.owner_name(declaration, namespace)
    declaration.name.absolute? ? declaration.name.to_s : "#{namespace}::#{declaration.name}"
  end

  def self.remove_duplicates(declarations, duplicate, namespace = "")
    declarations.each do |declaration|
      next unless declaration.is_a?(RBS::AST::Declarations::Class) || declaration.is_a?(RBS::AST::Declarations::Module)
      owner = owner_name(declaration, namespace)
      declaration.members.delete_if do |member|
        (member.is_a?(RBS::AST::Members::MethodDefinition) || member.is_a?(RBS::AST::Members::AttrReader)) &&
          duplicate[[owner, member.kind, member.name.to_s]]
      end
      remove_duplicates(declaration.members, duplicate, owner)
    end
  end

  def self.namespaces(declarations, namespace = "", result = {})
    declarations.each do |declaration|
      next unless declaration.is_a?(RBS::AST::Declarations::Class) || declaration.is_a?(RBS::AST::Declarations::Module)
      owner = owner_name(declaration, namespace)
      result[owner] ||= []
      result[owner] << declaration.type_params.map(&:to_s)
      namespaces(declaration.members, owner, result)
    end
    result
  end

  def self.link(application, dependencies)
    app = declarations(application)
    imported = declarations(dependencies)
    local_namespaces = namespaces(app)
    imported_namespaces = namespaces(imported)
    generic_conflicts = (local_namespaces.keys & imported_namespaces.keys).select do |owner|
      parameters = local_namespaces.fetch(owner) + imported_namespaces.fetch(owner)
      parameters.uniq.size > 1
    end
    raise "Incompatible generic dependency declarations: #{generic_conflicts.sort.join(', ')}" if generic_conflicts.any?
    local = methods(app)
    dependency = methods(imported)
    common = (local.keys & dependency.keys).sort_by { [_1[0], _1[1].to_s, _1[2]] }
    conflicts = common.reject { local.fetch(_1) == dependency.fetch(_1) }
    if conflicts.any?
      raise "Incompatible dependency declarations: #{conflicts.map { _1.join(' ') }.join(', ')}"
    end
    remove_duplicates(imported, common.to_h { [_1, true] })
    written = StringIO.new
    RBS::Writer.new(out: written).write(imported)
    combined = application + "\n" + written.string
    final = methods(declarations(combined))
    raise "Combined signature changes a known method" unless final == local.merge(dependency)
    [combined, { application_methods: local.size, dependency_methods: dependency.size,
      identical_duplicates: common, combined_methods: final.size }]
  end

  def self.certificate(report)
    app, deps, total = report.values_at(:application_methods, :dependency_methods, :combined_methods)
    shared = report.fetch(:identical_duplicates).size
    ["import DependencyCoverage", "open Sigfactory.DependencyCoverage",
      "theorem composed_methods_accounted_for : #{total} + #{shared} = #{app} + #{deps} := by decide"].join("\n") + "\n"
  end

  def self.observed_coverage_gaps(before, after, observations)
    previously_untyped = before.select { _1[:id] == "Sigfactory::UntypedCall" }
      .to_h { [_1.values_at(:path, :line, :column), true] }
    active = observations.select { _1["active"] }.group_by { _1.values_at("owner", "singleton", "name") }
    after.uniq.filter_map do |diagnostic|
      next unless diagnostic[:id] == "Ruby::NoMethod" && previously_untyped[diagnostic.values_at(:path, :line, :column)]
      match = diagnostic.fetch(:message).match(/\AType `(singleton\(::([\w:]+)\)|::([\w:]+))` does not have method `([^`]+)`\z/)
      next unless match
      owner = match[2] || match[3]
      candidates = active.fetch([owner, !match[2].nil?, match[4]], [])
      next unless candidates.one?
      source = candidates.first.slice("gem", "path", "line", "owner", "singleton", "name", "source_sha256")
      { diagnostic:, observation: source }
    end
  end
end

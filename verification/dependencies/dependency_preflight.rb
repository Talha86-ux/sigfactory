# frozen_string_literal: true

# Check whether the locked archives meet the known requirements.
# A ready entry can still fail when loaded.

require_relative "../contracts/contract"
require "pathname"
require "rbconfig"
require "prism"
require_relative "archive_dependency"
require_relative "dependency_entrypoints"
require_relative "inventory"

module DependencyPreflight
  EXTENSIONS = %w[.rb .so .bundle].freeze
  LOAD_CALLS = %i[require require_relative gem].freeze

  def self.requirements(source)
    parsed = Prism.parse(source)
    raise "Cannot parse verified entry point" unless parsed.success?
    eager_requirements(parsed.value.statements)
  end

  def self.eager_requirements(statements)
    return [] unless statements.is_a?(Prism::StatementsNode)
    statements.body.flat_map do |node|
      if node.is_a?(Prism::ClassNode) || node.is_a?(Prism::ModuleNode)
        eager_requirements(node.body)
      elsif node.is_a?(Prism::CallNode) && LOAD_CALLS.include?(node.name) &&
        (!node.receiver || %w[Kernel ::Kernel].include?(node.receiver.slice)) && !node.block
        arguments = node.arguments&.arguments || []
        if arguments.any? && arguments.all?(Prism::StringNode) && (node.name == :gem || arguments.one?)
          name, *constraints = arguments.map(&:unescaped)
          [{ kind: node.name, name:, constraints:, line: node.location.start_line }]
        else
          [{ kind: node.name, status: "dynamic", line: node.location.start_line }]
        end
      else
        []
      end
    end
  end

  def self.direct_entry_candidates(name)
    [name, name.tr("-", "_"), name.tr("-", "/")].uniq
  end

  def self.archive_catalog(inventory, cache, suggestions, unselected = [])
    requested = suggestions.group_by { _1.fetch(:name) }.transform_values { _1.map { |row| row.fetch(:path) } }
    features = Hash.new { |hash, feature| hash[feature] = [] }
    packages = inventory.fetch("gems").filter_map do |row|
      next unless row["sha256"]
      spec, archive = ArchiveDependency.verified_archive(row, cache)
      bodies = {}
      files = {}
      require_paths = spec.require_paths.map { _1.delete_suffix("/") + "/" }
      Inventory.sources(archive) do |path, entry|
        next unless EXTENSIONS.include?(File.extname(path))
        files[path] = true
        bodies[path] = entry.read if requested.fetch(spec.name, []).include?(path)
        require_paths.each do |prefix|
          next unless path.start_with?(prefix)
          feature = path.delete_prefix(prefix).delete_suffix(File.extname(path))
          features[feature] << { package: spec.name, path: }
          if File.extname(path) == ".rb" && unselected.include?(spec.name) && direct_entry_candidates(spec.name).include?(feature)
            bodies[path] ||= entry.read
          end
        end
      end
      [spec.name, { id: spec.full_name, version: spec.version, compatible: Gem::Platform.match_spec?(spec), files:, bodies: }]
    end.to_h
    [packages, features]
  end

  def self.direct_entries(names, packages, features, active)
    names.map do |name|
      candidates = direct_entry_candidates(name).flat_map do |entry|
        features.fetch(entry, []).filter_map do |provider|
          path = provider.fetch(:path)
          { name:, entry:, path: } if provider.fetch(:package) == name && File.extname(path) == ".rb"
        end
      end
      exact = candidates.select { _1.fetch(:entry) == name }
      selected = exact.empty? ? candidates : exact
      archive_verified = packages.key?(name)
      platform_compatible = packages.dig(name, :compatible) || false
      decision = { name:, candidates:, archive_verified:, platform_compatible: }
      status = if !archive_verified
        "no verified archive"
      elsif !platform_compatible
        "incompatible platform"
      elsif selected.empty?
        "no conventional Ruby entry"
      elsif !selected.one?
        "ambiguous conventional Ruby entry"
      end
      next decision.merge(status:) if status
      row = selected.first
      source = packages.fetch(name).fetch(:bodies).fetch(row.fetch(:path))
      loads = requirements(source).map { resolve(_1, row, packages, features, active) }
      decision.merge(row, status: "conventional Ruby entry", requirements: loads,
        source_sha256: Digest::SHA256.hexdigest(source))
    end
  end

  def self.feature_path(name)
    return unless name.match?(%r{\A[\w-]+(?:/[\w-]+|/\d+\.\d+)*(?:\.(?:rb|so|bundle))?\z})
    extension = File.extname(name)
    EXTENSIONS.include?(extension) ? name.delete_suffix(extension) : name
  end

  def self.stdlib_feature?(name)
    roots = RbConfig::CONFIG.values_at("rubylibdir", "archdir").compact
    roots.any? do |root|
      paths = EXTENSIONS.include?(File.extname(name)) ? [name] : EXTENSIONS.map { name + _1 }
      paths.any? { File.file?(File.join(root, _1)) }
    end
  end

  def self.package_status(name, packages, active)
    package = packages[name]
    return "not in verified lock" unless package
    return "incompatible platform" unless package.fetch(:compatible)
    active[name] == package.fetch(:id) ? "available" : "not activated"
  end

  def self.resolve(requirement, current, packages, features, active)
    return requirement if requirement[:status]
    name = requirement.fetch(:name)
    case requirement.fetch(:kind)
    when :gem
      status = package_status(name, packages, active)
      if status == "available" || status == "not activated"
        constraint = Gem::Requirement.new(*requirement.fetch(:constraints))
        status = "locked version outside requirement" unless constraint.satisfied_by?(packages.fetch(name).fetch(:version))
      end
      requirement.merge(status:, package: name, locked_id: packages.dig(name, :id))
    when :require_relative
      prefix = Pathname.new(current.fetch(:path)).dirname
      path = prefix.join(name).cleanpath.to_s
      paths = EXTENSIONS.include?(File.extname(path)) ? [path] : EXTENSIONS.map { path + _1 }
      seen = paths.find { packages.fetch(current.fetch(:name)).fetch(:files)[_1] }
      requirement.merge(status: seen ? "available" : "relative source missing", path: seen)
    when :require
      feature = feature_path(name)
      return requirement.merge(status: "unresolved feature path") unless feature
      providers = features.fetch(feature, [])
      if EXTENSIONS.include?(File.extname(name))
        providers = providers.select { File.extname(_1.fetch(:path)) == File.extname(name) }
      end
      provider_names = providers.map { _1.fetch(:package) }.uniq
      if providers.empty?
        status = stdlib_feature?(name) ? "available" : "feature absent from verified archives and Ruby"
        return requirement.merge(status:, provider: "Ruby standard library") if status == "available"
        return requirement.merge(status:)
      end
      if provider_names.size > 1
        return requirement.merge(status: "ambiguous provider", providers: provider_names.sort)
      end
      provider = provider_names.first
      requirement.merge(status: package_status(provider, packages, active), package: provider,
        locked_id: packages.fetch(provider).fetch(:id))
    end
  rescue Gem::Requirement::BadRequirementError
    requirement.merge(status: "unrecognized version requirement")
  end

  def self.run(inventory_path, cache, output)
    inventory_bytes = File.binread(inventory_path)
    runtime = JSON.parse(File.binread(File.join(output, "runtime.json")))
    scope = runtime.fetch("scope")
    raise "Entry-point inventory differs from the conformance lock" unless scope.fetch("parent_inventory_sha256") ==
      Digest::SHA256.hexdigest(inventory_bytes)
    active = scope.fetch("versions")
    proposal = DependencyEntrypoints.read(output)
    by_file = proposal.fetch(:suggestions).to_h { [[_1.fetch(:name), _1.fetch(:path)], _1] }
    proposal.dig(:storage, :suggestions)&.each do |row|
      key = row.values_at(:name, :path)
      existing = by_file[key] || row.slice(:name, :path, :entry).merge(candidates: 0)
      by_file[key] = existing.merge(storage_classes: row.fetch(:classes))
    end
    suggestions = by_file.values
    inventory = JSON.parse(inventory_bytes)
    unselected = inventory.fetch("gems").select { _1["direct"] && !active.key?(_1.fetch("name")) }.map { _1.fetch("name") }
    packages, features = archive_catalog(inventory, cache, suggestions, unselected)
    rows = suggestions.map do |row|
      source = packages.fetch(row.fetch(:name)).fetch(:bodies).fetch(row.fetch(:path))
      digest = Digest::SHA256.hexdigest(source)
      if row.fetch(:storage_classes, []).any? { _1.fetch(:sha256) != digest }
        raise "Storage entry source differs from its archive"
      end
      requires = requirements(source).map { resolve(_1, row, packages, features, active) }
      row.slice(:name, :entry, :path, :candidates, :storage_classes).merge(
        source_sha256: digest,
        requirements: requires, no_known_blocker: requires.all? { _1.fetch(:status) == "available" })
    end
    initial = direct_entries(unselected, packages, features, active)
    { entries: rows, direct_entries: initial, platform: Gem::Platform.local.to_s,
      scope: "Literal loads directly in entry bodies or their class or module bodies",
      summary: { entries: rows.size, without_known_blocker: rows.count { _1[:no_known_blocker] },
        direct_entries: initial.map { _1.fetch(:status) }.tally,
        blocked_requirements: rows.flat_map { _1.fetch(:requirements) }.map { _1.fetch(:status) }.reject { _1 == "available" }.tally } }
  end

  def self.certificate(report)
    rows = report.fetch(:entries)
    declarations = rows.map do |row|
      statuses = row.fetch(:requirements).map { _1.fetch(:status) == "available" }.join(", ")
      "([#{statuses}], #{row.fetch(:no_known_blocker)})"
    end
    initial = report.fetch(:direct_entries, []).map do |row|
      candidates = row.fetch(:candidates)
      exact = candidates.count { _1.fetch(:entry) == row.fetch(:name) }
      allowed = row.fetch(:archive_verified) && row.fetch(:platform_compatible)
      chosen = row.fetch(:status) == "conventional Ruby entry"
      "(#{allowed}, #{exact}, #{candidates.size}, #{chosen})"
    end
    ["import DependencyCoverage", "open Sigfactory.DependencyCoverage",
      "def preflightEntries : List (List Bool × Bool) := [", declarations.join(",\n"), "]",
      "theorem preflight_ready_matches_requirements : preflightEntries.all checkPreflight = true := #{Contracts::Lean::DECIDED}",
      "def directEntries : List (Bool × Nat × Nat × Bool) := [", initial.join(",\n"), "]",
      "theorem direct_entries_match_archives : directEntries.all checkDirectEntry = true := #{Contracts::Lean::DECIDED}"].join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  inventory, cache, output = ARGV
  result = DependencyPreflight.run(inventory, cache, output)
  File.write(File.join(output, "EntrypointPreflightChecks.lean"), DependencyPreflight.certificate(result))
  File.write(File.join(output, "entrypoint-preflight.json"), JSON.pretty_generate(result) + "\n")
  puts result.fetch(:summary).inspect
end

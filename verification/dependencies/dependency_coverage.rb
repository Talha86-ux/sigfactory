# frozen_string_literal: true

# Count the outcomes of dependency checks and certify their totals.
# The writers supply the evidence and the signatures.

require_relative "../contracts/contract"
require "digest"
require "json"
require "rbs"
require_relative "../returns/dependency_storage_environment"
require_relative "dependency_native_sqlite"
require_relative "dependency_native_prism"

module DependencyCoverage
  TYPE_COUNTS = %w[constrained shape_only top untyped].freeze
  CANDIDATE_COUNTS = %w[emitted rejected conformance_unsupported uninferred outside_conformance].freeze
  STORAGE_COUNTS = %i[candidate_classes emitted_classes unresolved_classes constructor_entries reader_entries identity_checks].freeze

  def self.read(inventory_path, output)
    paths = {
      inventory: inventory_path,
      selected: File.join(output, "source.json"),
      runtime: File.join(output, "runtime.json"),
      evidence: File.join(output, "sig/evidence.json"),
      rbs: File.join(output, "sig/readers.rbs")
    }
    bytes = paths.transform_values { File.binread(_1) }
    hashes = bytes.transform_values { Digest::SHA256.hexdigest(_1) }
    inventory, selected, runtime, evidence = bytes.values_at(:inventory, :selected, :runtime, :evidence).map { JSON.parse(_1) }
    scope = runtime.fetch("scope")
    valid = scope == selected.fetch("isolation") && scope.fetch("parent_inventory_sha256") == hashes[:inventory] &&
      inventory.fetch("lock") == selected.fetch("lock") && inventory.fetch("lock") == runtime.fetch("lock") &&
      hashes[:selected] == runtime.fetch("inventory_sha256") &&
      evidence.values_at("inventory_sha256", "runtime_sha256", "rbs_sha256") ==
        hashes.values_at(:selected, :runtime, :rbs)
    raise "Coverage inputs describe different dependency runs" unless valid
    report = render(inventory, selected, scope, evidence, bytes.fetch(:rbs))
    if runtime.key?("stored")
      stored, storage, storage_evidence = DependencyStorageEnvironment.read(output, runtime, bytes.fetch(:rbs))
      hashes[:stored_rbs] = Digest::SHA256.hexdigest(stored)
      hashes[:stored_evidence] = Digest::SHA256.hexdigest(storage_evidence)
      add_storage(report, selected, storage)
    end
    if runtime.key?("native_sqlite")
      native = DependencyNativeSQLite.read(output, selected, runtime)
      hashes[:native_sqlite_rbs] = Digest::SHA256.hexdigest(native)
      calls = rbs_members(native)
      sqlite = runtime.fetch("native_sqlite")
      observations = sqlite.fetch("values", [])
      raise "Native SQLite calls differ from observations" unless calls.size == observations.size
      report[:native_sqlite] = calls.to_a.zip(observations).map do |(key, method), value|
        cases = key == ["SQLite3::Statement", false, "step"] ? [value, sqlite.fetch("exhausted")] : [value]
        [method.type.return_type.to_s, cases]
      end
      add_native(report, "sqlite3", :native_sqlite_members, calls.size)
      prepare = DependencyNativeSQLite.read_prepare(output, selected, runtime)
      unless prepare.empty?
        hashes[:sqlite_prepare_rbs] = Digest::SHA256.hexdigest(prepare)
        report[:sqlite_prepare] = sqlite.fetch("prepare")
        report.fetch(:summary)[:sqlite_prepare_members] = 1
        report.fetch(:summary)[:total_rbs_members] += 1
      end
      cursor = DependencySQLiteCursor.read(output, selected, runtime)
      unless cursor.empty?
        hashes[:sqlite_cursor_rbs] = Digest::SHA256.hexdigest(cursor)
        report[:sqlite_cursor] = sqlite.fetch("cursor")
        count = rbs_members(cursor).size
        report.fetch(:summary)[:sqlite_cursor_members] = count
        report.fetch(:summary)[:total_rbs_members] += count
      end
    end
    if runtime.key?("native_prism")
      prism = DependencyNativePrism.read(output, selected, runtime)
      hashes[:native_prism_rbs] = Digest::SHA256.hexdigest(prism)
      add_native(report, "prism", :native_prism_members, rbs_members(prism).size)
      report[:native_prism] = runtime.dig("native_prism", "flags") unless prism.empty?
      nodes, fields = DependencyPrismNodes.read(output, selected, runtime)
      unless nodes.empty?
        hashes[:prism_node_rbs] = Digest::SHA256.hexdigest(nodes)
        parsed = rbs_members(nodes)
        report[:prism_nodes] = fields.map do |field|
          key = [field.fetch(:owner).delete_prefix("::"), false, field.fetch(:field)]
          [field.fetch(:kind), parsed.fetch(key).type.return_type.to_s]
        end
        add_native(report, "prism", :prism_node_members, parsed.size)
      end
    end
    report.merge(inputs: hashes)
  end

  def self.parameter_types(function)
    positional = function.required_positionals + function.optional_positionals + function.trailing_positionals
    keywords = function.required_keywords.values + function.optional_keywords.values
    (positional + keywords + [function.rest_positionals, function.rest_keywords]).compact.map(&:type)
  end

  def self.includes_type?(type, kind)
    type.is_a?(kind) || type.each_type.any? { includes_type?(_1, kind) }
  end

  def self.type_kind(type)
    return "untyped" if includes_type?(type, RBS::Types::Bases::Any)
    return "top" if type.is_a?(RBS::Types::Bases::Top)
    return "shape_only" if includes_type?(type, RBS::Types::Bases::Top)
    "constrained"
  end

  def self.rbs_members(signature)
    declarations = RBS::Parser.parse_signature(signature).last
    members = declarations.flat_map do |declaration|
      owner = declaration.name.to_s.delete_prefix("::")
      declaration.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
        key = [owner, method.kind == :singleton, method.name.to_s]
        raise "Unexpected overloaded dependency method" unless method.overloads.one?
        [key, method.overloads.first.method_type]
      end
    end
    raise "Duplicate dependency declaration" unless members.to_h.size == members.size
    members.to_h
  end

  def self.method_key(method)
    method.values_at("path", "owner", "singleton", "name")
  end

  def self.type_counts(types)
    counts = TYPE_COUNTS.to_h { [_1, 0] }
    types.each { counts[type_kind(_1)] += 1 }
    counts
  end

  def self.package(row, selected, activation, emitted, rejected, signature_members)
    raise "Activation differs from the locked package" if activation && activation != row["id"]
    candidates = row.fetch("methods", [])
    inferred = candidates.count { _1["evidence"] }
    counts = CANDIDATE_COUNTS.to_h { [_1, 0] }
    unless selected
      raise "Signatures for a dependency outside the conformance plan" if emitted.any? || rejected.any?
      counts["outside_conformance"] = candidates.size
    else
      selected_methods = selected.fetch("methods")
      unless selected.fetch("id") == row.fetch("id") && selected.fetch("sha256") == row.fetch("sha256") &&
        selected_methods.map { method_key(_1) }.tally == candidates.map { method_key(_1) }.tally
        raise "Selected source methods differ from the original inventory"
      end
      checkable = selected_methods.filter_map { method_key(_1) if _1["evidence"] }
      outcomes = (emitted + rejected).map { _1.fetch("key").drop(1) }
      raise "Missing or duplicate conformance outcome" unless checkable.tally == outcomes.tally
      counts.merge!("emitted" => emitted.size, "rejected" => rejected.size,
        "conformance_unsupported" => inferred - checkable.size, "uninferred" => candidates.size - inferred)
    end
    raise "Invalid candidate partition" unless counts.values.all? { _1 >= 0 } && counts.values.sum == candidates.size
    functions = emitted.map { signature_members.fetch(_1.fetch("key").last(3)) }
    {
      name: row.fetch("name"), version: row["id"], direct: row.fetch("direct"),
      toolchain: row.fetch("toolchain", false),
      archive: row["sha256"] ? "verified" : row.fetch("error", "unavailable"),
      selected: !!selected, activated: !!activation, native_files: row.fetch("native", []).size,
      public_source_candidates: candidates.size, inferred_source_candidates: inferred,
      outcomes: counts, parameter_slots: type_counts(functions.flat_map { parameter_types(_1.type) }),
      return_types: type_counts(functions.map { _1.type.return_type }),
      rejected_reasons: rejected.map { _1.fetch("reason") }.tally.sort.to_h
    }
  end

  def self.totals(packages, field, keys)
    keys.to_h { |key| [key, packages.sum { _1.fetch(field).fetch(key) }] }
  end

  def self.add_storage(report, selected, storage)
    verified, rejected = storage.values_at(:verified, :rejected).map { _1.group_by { |row| row.fetch("gem") } }
    source = selected.fetch("gems").to_h { [_1.fetch("name"), _1.fetch("stored", [])] }
    raise "Storage evidence for an unselected gem" unless ((verified.keys | rejected.keys) - source.keys).empty?
    key = ->(row) { row.values_at("owner", "path", "constructor", "sha256") }
    packages = report.fetch(:packages)
    packages.each do |package|
      name = package.fetch(:name)
      entries = verified.fetch(name, [])
      unresolved = rejected.fetch(name, [])
      candidates = source.fetch(name, [])
      unless candidates.map(&key).tally == (entries + unresolved).map(&key).tally
        raise "Storage candidates and conformance outcomes disagree for #{name}"
      end
      package[:stored] = { candidate_classes: candidates.size, emitted_classes: entries.size, unresolved_classes: unresolved.size,
        constructor_entries: 2 * entries.size, reader_entries: entries.sum { _1.fetch("readers", [_1]).size },
        identity_checks: entries.sum { _1.fetch("identity_checks") } }
    end
    summary = report.fetch(:summary)
    totals = totals(packages, :stored, STORAGE_COUNTS)
    summary[:stored] = totals
    summary[:total_rbs_members] = summary.fetch(:outcomes).fetch("emitted") + totals.fetch(:constructor_entries) + totals.fetch(:reader_entries)
    summary[:packages_with_generated_rbs] = packages.count do |package|
      package.fetch(:outcomes).fetch("emitted").positive? || package.fetch(:stored).fetch(:emitted_classes).positive?
    end
  end

  def self.add_native(report, name, label, count)
    package = report.fetch(:packages).find { _1.fetch(:name) == name }
    already_counted = package.values_at(:native_prism_members, :native_sqlite_members, :prism_node_members).compact.any?(&:positive?)
    package[label] = count
    summary = report.fetch(:summary)
    summary[label] = count
    summary[:total_rbs_members] += count
    if count.positive? && !already_counted && package.fetch(:outcomes).fetch("emitted").zero? && package.fetch(:stored).fetch(:emitted_classes).zero?
      summary[:packages_with_generated_rbs] += 1
    end
  end

  def self.render(inventory, selected, scope, evidence, signature)
    selected_rows = selected.fetch("gems").to_h { [_1.fetch("name"), _1] }
    activation = scope.fetch("versions")
    entries = scope.fetch("entries")
    transitive = scope.fetch("transitive_loads", {})
    expected = entries.keys + transitive.keys
    raise "Conformance plan differs from the selected inventory" unless selected_rows.keys.sort == expected.sort
    transitive.each do |name, paths|
      valid = activation.key?(name) && paths.any? && paths == paths.uniq.sort && paths.all? { _1.end_with?(".rb") } &&
        (paths - scope.fetch("loaded_features").fetch(name)).empty?
      raise "Invalid transitive load observations for #{name}" unless valid
    end
    members = rbs_members(signature)
    declared = evidence.fetch("emitted")
    raise "Emitted declarations and RBS disagree" unless declared.map { _1.fetch("key").last(3) }.tally == members.keys.tally
    emitted = declared.group_by { _1.fetch("key").first }
    rejected = evidence.fetch("rejected").group_by { _1.fetch("key").first }
    packages = inventory.fetch("gems").map do |row|
      name = row.fetch("name")
      package(row, selected_rows[name], activation[name], emitted.fetch(name, []), rejected.fetch(name, []), members).
        merge(entry_points: entries.fetch(name, []), transitive_entry_files: transitive.fetch(name, []))
    end
    names = packages.map { _1.fetch(:name) }
    raise "Duplicate locked dependency" unless names.uniq == names
    raise "Conformance package outside the lockfile" unless ((activation.keys | selected_rows.keys | emitted.keys | rejected.keys) - names).empty?
    summary = {
      locked_packages: packages.size, verified_archives: packages.count { _1[:archive] == "verified" },
      selected_packages: selected_rows.size, activated_packages: activation.size,
      packages_with_rbs: emitted.size, public_source_candidates: packages.sum { _1[:public_source_candidates] },
      outcomes: totals(packages, :outcomes, CANDIDATE_COUNTS),
      parameter_slots: totals(packages, :parameter_slots, TYPE_COUNTS),
      return_types: totals(packages, :return_types, TYPE_COUNTS)
    }
    if scope.key?("transitive_loads")
      summary.merge!(explicit_packages: entries.size, transitively_observed_packages: transitive.size)
    end
    groups = packages.group_by do |package|
      next :toolchain if package[:toolchain]
      package[:direct] ? :direct : :transitive
    end
    summary[:by_dependency] = %i[direct transitive toolchain].to_h do |kind|
      group = groups.fetch(kind, [])
      [kind, { packages: group.size, with_rbs: group.count { _1.fetch(:outcomes).fetch("emitted").positive? },
        public_source_candidates: group.sum { _1[:public_source_candidates] }, outcomes: totals(group, :outcomes, CANDIDATE_COUNTS) }]
    end
    { summary:, packages: }
  end

  def self.certificate(report)
    packages = report.fetch(:packages)
    rows = packages.map do |package|
      numbers = [package.fetch(:public_source_candidates), *CANDIDATE_COUNTS.map { package.fetch(:outcomes).fetch(_1) }]
      "⟨#{numbers.join(', ')}⟩"
    end
    total = report.fetch(:summary)
    numbers = [total.fetch(:public_source_candidates), *CANDIDATE_COUNTS.map { total.fetch(:outcomes).fetch(_1) }]
    proof = ["import DependencyCoverage", "open Sigfactory.DependencyCoverage", "", "def covered : List Counts := [",
      rows.join(",\n"), "]",
      "theorem each_package_accounts : covered.all accounts = true := #{Contracts::Lean::DECIDED}",
      "theorem aggregate_matches : aggregate covered = ⟨#{numbers.join(', ')}⟩ := #{Contracts::Lean::DECIDED}"]
    if total.key?(:explicit_packages)
      proof << "theorem selected_packages_accounted_for : #{total.fetch(:explicit_packages)} + #{total.fetch(:transitively_observed_packages)} = #{total.fetch(:selected_packages)} := by decide"
    end
    if total[:stored]
      rows = packages.map { "⟨#{package_counts(_1.fetch(:stored))}⟩" }
      native = total.fetch(:native_sqlite_members, 0) + total.fetch(:native_prism_members, 0) + total.fetch(:prism_node_members, 0)
      sqlite_wrappers = total.fetch(:sqlite_prepare_members, 0) + total.fetch(:sqlite_cursor_members, 0)
      proof.concat(["def storedCovered : List StorageCounts := [", rows.join(",\n"), "]",
        "theorem stored_candidates_accounted_for : storedCovered.all accountsStorage = true := #{Contracts::Lean::DECIDED}",
        "theorem stored_aggregate_matches : aggregateStorage storedCovered = ⟨#{package_counts(total.fetch(:stored))}⟩ := #{Contracts::Lean::DECIDED}",
        "theorem generated_members_match : (aggregate covered).emitted + (aggregateStorage storedCovered).constructorEntries + (aggregateStorage storedCovered).readerEntries + #{native} + #{sqlite_wrappers} = #{total.fetch(:total_rbs_members)} := #{Contracts::Lean::DECIDED}"])
    end
    if (native_cases = report[:native_sqlite])
      row_type = RBS::Parser.parse_type(DependencyNativeSQLite::TYPES.fetch("row")).to_s
      rows = native_cases.map do |type, cases|
        expected = { "::Integer" => ".integer", "bool" => ".boolean", "self" => ".receiver", row_type => ".nullableRow" }.fetch(type)
        "(#{expected}, [#{cases.map { native_value(_1) }.join(', ')}])"
      end
      proof.concat(["def nativeSQLiteCalls : List (NativeType × List NativeValue) := [#{rows.join(', ')}]",
        "theorem native_sqlite_contracts_match : nativeSQLiteCalls.all checkNativeCases = true := #{Contracts::Lean::DECIDED}",
        "theorem native_sqlite_count_matches : nativeSQLiteCalls.length = #{total.fetch(:native_sqlite_members)} := #{Contracts::Lean::DECIDED}"])
    end
    if (prepare = report[:sqlite_prepare])
      proof << "theorem sqlite_prepare_observed : checkPrepare #{prepare.fetch('no_block')} #{prepare.fetch('yielded_statement')} #{prepare.fetch('returns_block_value')} #{prepare.fetch('closes_after_block')} #{prepare.fetch('closes_after_exception')} = true := by decide"
    end
    if (cursor = report[:sqlite_cursor])
      proof << "theorem sqlite_cursor_observed : checkCursor #{DependencySQLiteCursor::FLAGS.map { cursor.fetch(_1) }.join(' ')} = true := by decide"
    end
    if (prism = report[:native_prism])
      proof << "theorem native_prism_observed : checkPrism #{DependencyNativePrism::FLAGS.map { prism.fetch(_1) }.join(' ')} = true := by decide"
    end
    if (fields = report[:prism_nodes])
      cases = { "node" => "node", "node?" => "optionalNode", "node[]" => "nodeList", "location" => "location",
        "location?" => "optionalLocation", "constant" => "symbol", "constant?" => "optionalSymbol", "constant[]" => "symbolList",
        "integer" => "integer", "uint8" => "byte", "uint32" => "uint32", "double" => "floating", "string" => "string" }
      shapes = DependencyPrismNodes::TYPES.to_h { |kind, (type, _)| [type, cases.fetch(kind)] }
      shapes["::Integer"] = "integer"
      rows = fields.map { |kind, type| "(.#{cases.fetch(kind)}, .#{shapes.fetch(type)})" }
      proof.concat(["def prismNodeFields : List (PrismField × PrismField) := [", rows.join(",\n"), "]",
        "theorem prism_node_types_match : prismNodeFields.all checkPrismField = true := #{Contracts::Lean::DECIDED}",
        "theorem prism_node_count_matches : prismNodeFields.length = #{total.fetch(:prism_node_members)} := #{Contracts::Lean::DECIDED}"])
    end
    proof.join("\n") + "\n"
  end

  def self.native_value(value)
    case value
    when Integer then ".integer (#{value} : Int)"
    when true, false then ".boolean #{value}"
    when "self" then ".receiver true"
    when nil then ".null"
    when Array
      tags = { Integer => ".integer", Float => ".floating", String => ".string", NilClass => ".null" }
      ".row [#{value.map { tags.fetch(_1.class, '.other') }.join(', ')}]"
    else raise "Unexpected SQLite native value"
    end
  end

  def self.package_counts(row)
    STORAGE_COUNTS.map { row.fetch(_1) }.join(", ")
  end
end

if $PROGRAM_NAME == __FILE__
  inventory, output = ARGV
  result = DependencyCoverage.read(inventory, output)
  File.write(File.join(output, "DependencyCoverageChecks.lean"), DependencyCoverage.certificate(result))
  File.write(File.join(output, "coverage.json"), JSON.pretty_generate(result) + "\n")
  puts result.fetch(:summary).inspect
end

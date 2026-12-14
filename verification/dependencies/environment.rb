# frozen_string_literal: true

# Assemble a conditional reader environment from the same source and boot.
# Record each rejection separately from the emitted method declarations.
require "json"
require "digest"
require "rbs"
require_relative "../returns/readers"
require_relative "../returns/guard_selection"

class ReaderEnvironment
  def initialize(inventory, boot)
    raise "Different locks" unless inventory.fetch("lock") == boot.fetch("lock")

    if boot["guarded"]
      gems = inventory.fetch("gems")
      written = gems.flat_map { |g| g.fetch("methods").map { _1.merge("gem" => g.fetch("name")) } }
      audit = GuardSelection.audit(gems, written, boot.fetch("observed"))
      raise "Changed branch evidence" unless audit[:rows] == boot.fetch("guarded").fetch("rows")
      active = audit[:rows].reject { _1["rejection"] }.group_by { _1.fetch("gem") }
      inventory = inventory.merge("gems" => inventory.fetch("gems").map do |gem|
        gem.merge("methods" => gem.fetch("methods") + active.fetch(gem.fetch("name"), []))
      end)
    end
    @owners = boot.fetch("owners")
    @totals = inventory.fetch("gems").to_h { [_1.fetch("name"), _1.fetch("methods").size] }
    @methods = {}
    inventory.fetch("gems").each do |gem|
      gem.fetch("methods").each do |method|
        next unless method["evidence"]

        key = [gem.fetch("name"), *method.values_at("path", "owner", "singleton", "name")]
        raise "Duplicate inferred method" if @methods.key?(key)
        @methods[key] = method
      end
    end
    readers = boot.fetch("readers")
    @gaps = readers.fetch("gaps").to_h { [_1.fetch("base"), _1.fetch("gaps")] }
    @matched = readers.fetch("matched").to_h { [_1, true] }
    @index_checks = boot.fetch("indices", []).to_h { [_1.fetch("key"), _1.fetch("cases")] }
    @record_checks = boot.fetch("records", []).to_h { [_1.fetch("key"), _1.fetch("cases")] }
    @tuple_checks = boot.fetch("tuples", []).to_h { [_1.fetch("key"), _1.fetch("cases")] }
    @branch_checks = boot.fetch("branches", []).to_h { [_1.fetch("key"), _1.fetch("cases")] }
    @literal_checks = boot.fetch("literals", []).to_h { [_1.fetch("key"), _1.fetch("cases")] }
    @receiver_checks = boot.fetch("receiver_returns", []).to_h { [_1.fetch("key"), _1.fetch("cases")] }
    @widened = readers.fetch("widened").to_h { [_1.fetch("base"), _1] }
    @conflicts = readers.fetch("conflicts").map { _1.fetch("base") }.uniq
    @core = RBS::Environment.from_loader(RBS::EnvironmentLoader.new).resolve_type_names.class_decls
                            .transform_keys { _1.to_s.delete_prefix("::") }
  end

  # A class may live inside one of its own descendants' namespaces, so
  # namespace and superclass dependencies need a visited set.
  def dependencies(owner)
    pending = [owner]
    seen = {}
    until pending.empty?
      name = pending.pop
      next if seen.key?(name)
      info = @owners[name]
      return [nil, "unresolved owner #{name}"] unless info
      return [nil, "private constant #{name}"] unless info.fetch("public")
      seen[name] = info
      if (core = @core[name])
        kind = core.is_a?(RBS::Environment::ClassEntry) ? "class" : "module"
        return [nil, "core kind conflict #{name}"] unless kind == info.fetch("kind")
        return [nil, "missing type arguments for #{name}"] unless core.type_params.empty?
        next
      end
      pending << name.rpartition("::").first if name.include?("::")
      next unless info.fetch("kind") == "class"
      return [nil, "unnamed or unbound parent of #{name}"] unless info["parent"]

      pending << info["parent"]
    end
    [seen, nil]
  end

  def assemble
    emitted = []
    rejected = []
    owners = {}
    @methods.each do |key, method|
      owner = key[2]
      unless @matched[key]
        rejected << { key:, reason: "no unique active definition with matching source" }
        next
      end
      closure, reason = dependencies(owner)
      reason ||= "owner kind changed" unless @owners.dig(owner, "kind") == method.fetch("kind")
      reason ||= "incompatible or unknown dispatch" if @gaps.key?(key)
      if method.fetch("evidence")["receiver"] && @receiver_checks.fetch(key, 0).zero?
        reason ||= "no receiver available for conformance"
      end
      evidence = method.fetch("evidence")
      if evidence["indexed"] && @index_checks.fetch(key, 0).zero?
        reason ||= "no indexed conformance"
      end
      if evidence["record"] && @record_checks.fetch(key, 0).zero?
        reason ||= "no record conformance"
      end
      if evidence["tuple"] && @tuple_checks.fetch(key, 0).zero?
        reason ||= "no tuple conformance"
      end
      if evidence["branches"] && @branch_checks.fetch(key, 0).zero?
        reason ||= "no complete branch conformance"
      end
      if !evidence["branches"] && !evidence["tuple"] && !evidence["record"] && !evidence["indexed"] && (evidence["empty_body"] || evidence["isolated_conformance"] == "literals" || ((evidence["formals"] || evidence["flow"]) && !evidence["receiver"] && !evidence.key?("projection"))) &&
          @literal_checks.fetch(key, 0).zero?
        reason ||= "no literal conformance"
      end
      reason ||= "unresolved override" if @conflicts.include?(key) && !@widened[key]
      if reason
        rejected << { key:, reason:, gaps: @gaps[key] }.compact
        next
      end
      owners.merge!(closure)
      type = evidence.fetch("type")
      assumptions = evidence.fetch("assumptions").dup
      assumptions << "unobserved overrides preserve the declared result"
      if (join = @widened[key])
        raise "Unsupported join" unless %w[true false].include?(type)
        type = "bool"
        assumptions << join.fetch("assumption")
      end
      emitted << { key:, evidence:, type:, assumptions:, overrides: join&.fetch("children") }
    end
    by_owner = emitted.group_by { _1[:key][2] }
    declarations = owners.sort.filter_map do |name, info|
      members = by_owner.fetch(name, [])
      next if @core.key?(name) && members.empty?

      parent = info["parent"] unless @core.key?(name)
      header = "#{info.fetch("kind")} ::#{name}"
      header += " < ::#{parent}" if parent
      lines = members.sort_by { |m| [m[:key][3].to_s, m[:key][4]] }.map do |m|
        _, _, _, singleton, method = m.fetch(:key)
        evidence = m.fetch(:evidence)
        function = Readers.function(m.fetch(:type), evidence["projection"], evidence.fetch("formals", []).size,
                                    optional: evidence.fetch("optional_defaults", {}).size,
                                    keywords: evidence.fetch("keywords", {}).transform_values { _1.fetch("kind") },
                                    tuple: evidence["tuple"]&.map { _1.transform_keys(&:to_sym) },
                                    record: evidence["record"]&.transform_values { _1.transform_keys(&:to_sym) },
                                    indexed: evidence.dig("indexed", "slot"))
        "  def #{'self.' if singleton}#{method}: #{function}"
      end
      [header, *lines, "end"].join("\n")
    end
    text = declarations.join("\n\n") + "\n"
    parsed = RBS::Parser.parse_signature(text).last
    raise "Lost members" unless parsed.sum { _1.members.size } == emitted.size

    summary = { indexed_tuple_returns: emitted.count { _1[:evidence].dig("indexed", "indices") },
                indexed_returns: emitted.count { _1[:evidence]["indexed"] },
                local_binding_returns: emitted.count { _1[:evidence]["flow"] },
                record_returns: emitted.count { _1[:evidence]["record"] },
                tuple_returns: emitted.count { _1[:evidence]["tuple"] },
                literal_branch_returns: emitted.count { _1[:evidence]["branches"] },
                keyword_literal_returns: emitted.count { _1[:evidence]["keywords"] },
                optional_literal_returns: emitted.count { _1[:evidence]["optional_defaults"] },
                empty_body_returns: emitted.count { _1[:evidence]["empty_body"] },
                receiver_returns: emitted.count { _1[:evidence]["receiver"] },
                projected_returns: emitted.count { _1[:evidence].key?("projection") },
                parameter_slots: emitted.sum { _1[:evidence].fetch("formals", []).size },
                total: @totals.values.sum, inferred: @methods.size, emitted: emitted.size, gems: emitted.map { _1[:key].first }.uniq.size,
                declarations: declarations.size, rejected: rejected.map { _1[:reason] }.tally }
    coverage = @totals.to_h do |name, total|
      accepted = emitted.count { _1[:key].first == name }
      discarded = rejected.count { _1[:key].first == name }
      [name, { candidates: total, emitted: accepted, rejected: discarded, without_inference: total - accepted - discarded }]
    end
    [text, { summary:, coverage:, owners:, emitted:, rejected: }]
  end
end

if $PROGRAM_NAME == __FILE__
  input, snapshot, destination = ARGV
  bytes = File.binread(input)
  boot = JSON.parse(File.read(snapshot))
  digest = Digest::SHA256.hexdigest(bytes)
  abort "Runtime snapshot belongs to another inventory" unless digest == boot.fetch("inventory_sha256")
  text, report = ReaderEnvironment.new(JSON.parse(bytes), boot).assemble
  report.merge!(inventory_sha256: digest, runtime_sha256: Digest::SHA256.file(snapshot).hexdigest,
                rbs_sha256: Digest::SHA256.hexdigest(text))
  Dir.mkdir(destination)
  File.write(File.join(destination, "readers.rbs"), text)
  File.write(File.join(destination, "evidence.json"), JSON.pretty_generate(report))
  puts report[:summary].inspect
end

# frozen_string_literal: true

require "digest"
require_relative "reader_compatibility"

module DependencyObservation
  module_function

  # Only use names that resolve back to the very same object. Avoid triggering
  # autoloads while looking up a path through its original namespaces.
  def bound_owner?(owner, mod)
    scope = Object
    owner.split("::").each do |part|
      return false unless Module === scope
      return false if Module.instance_method(:autoload?).bind_call(scope, part, false)
      return false unless Module.instance_method(:const_defined?).bind_call(scope, part, false)

      scope = Module.instance_method(:const_get).bind_call(scope, part, false)
    end
    BasicObject.instance_method(:equal?).bind_call(scope, mod)
  end

  def snapshot(gems)
    roots = gems.to_h do |row|
      spec = Gem.loaded_specs.fetch(row.fetch("name"))
      raise "Different version of #{spec.name}" unless spec.full_name == row.fetch("id")
      [spec.full_gem_path + "/", spec.name]
    end
    paths = {}
    digests = {}
    methods = []
    parents = {}
    owners = {}
    public_names = Hash.new { |h, scope| h[scope] = Module.instance_method(:constants).bind_call(scope, false) }.compare_by_identity
    unattributed = Hash.new(0)
    scopes = {}.compare_by_identity
    modules = ObjectSpace.each_object(Module).to_a
    modules.each do |mod|
      owner = Module.instance_method(:name).bind_call(mod)
      next unless owner && owner.match?(/\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)

      bound = bound_owner?(owner, mod)
      if bound
        prefix, _, leaf = owner.rpartition("::")
        namespace = prefix.empty? ? Object : Module.instance_method(:const_get).bind_call(Object, prefix, false)
        owners[owner] = { kind: Class === mod ? "class" : "module", public: public_names[namespace].include?(leaf.to_sym) }
      end
      if bound && Class === mod
        parent = Class.instance_method(:superclass).bind_call(mod)
        if parent
          name = Module.instance_method(:name).bind_call(parent)
          owners[owner][:parent] = name && bound_owner?(name, parent) ? name : nil
          parents[owner] = owners[owner][:parent]
        end
      end
      [mod, Kernel.instance_method(:singleton_class).bind_call(mod)].each_with_index do |scope, index|
        scopes[scope] = [owner, index == 1] if bound
        Module.instance_method(:public_instance_methods).bind_call(scope, false).each do |name|
          method = Module.instance_method(:instance_method).bind_call(scope, name)
          active = bound && method.owner == scope
          method = method.super_method while method && method.owner != scope
          path, line = method&.source_location
          unless path
            unattributed[:no_source] += 1
            next
          end
          root = paths.fetch(path) { paths[path] = roots.keys.find { path.start_with?(_1) } }
          unless root
            unattributed[:outside_gem_roots] += 1
            next
          end
          digest = digests.fetch(path) { digests[path] = Digest::SHA256.file(path).hexdigest if File.file?(path) }
          methods << { active:, source_sha256: digest, gem: roots.fetch(root), path: path.delete_prefix(root), line:, owner:,
                       singleton: index == 1, name: name.to_s, parameters: method.parameters.map { _1.compact.map(&:to_s) } }
        end
      end
    end
    [methods.sort_by { |m| m.values_at(:gem, :path, :owner, :name) + [m[:singleton].to_s, m[:line]] }, unattributed, parents, owners.sort.to_h, scopes]
  end

  def key(method)
    method.values_at("gem", "path", "owner", "singleton", "name")
  end

  # A named subclass can dispatch to an untyped override, a module, or even
  # an undef. Do not let the ancestor signature hide that observation.
  def dispatch_gaps(readers, source, scopes)
    matched = readers.fetch(:matched)
    by_scope = matched.group_by { _1[2, 2] }
    by_method = matched.to_h { |k| [k.last(3), k] }
    results = Hash.new { |hash, key| hash[key] = [] }
    scopes.each do |scope, receiver|
      Module.instance_method(:ancestors).bind_call(scope).each do |ancestor|
        next if BasicObject.instance_method(:equal?).bind_call(ancestor, scope)
        candidates = by_scope[scopes[ancestor]]
        next unless candidates

        candidates.each do |base|
          name = base.last
          if !Module.instance_method(:public_method_defined?).bind_call(scope, name)
            results[base] << { receiver:, reason: "not public" }
            next
          end
          actual = Module.instance_method(:instance_method).bind_call(scope, name).owner
          next if BasicObject.instance_method(:equal?).bind_call(actual, ancestor)

          target = scopes[actual]
          child = target && by_method[[*target, name]]
          if child
            types = [base, child].map { |k| source.fetch(k).first.fetch("evidence").fetch("type") }
            # Two polymorphic methods must agree on arity and the projected slot.
            signatures = [base, child].map { |k| ReaderCompatibility.shape(source.fetch(k).first) }
            next if signatures.first == signatures.last && ReaderCompatibility.accepts?(*types)
            next if signatures.first == signatures.last && readers[:widened].any? { |w| w[:base] == base && w[:children].include?(child) }
          end
          results[base] << { receiver:, target:, reason: child ? "different mixin result" : "unknown override" }
        end
      end
    end
    results.sort_by { |base, _| base.to_s }.map { |base, gaps| { base:, gaps: gaps.sort_by { _1[:receiver].to_s } } }
  end

  # Compare only concrete implementations found on both sides. Missing overrides
  # and mixins remain unknown. A matching line does not prove a return type.
  def audit_readers(source, runtime, unique, parents)
    inferred = source.keys.select { |k| source[k].one? && source[k].first["evidence"] }
    matched = (unique & inferred).select do |k|
      observed = runtime[k].first
      observed["active"] && observed["parameters"] == source[k].first.fetch("parameters") &&
        observed["source_sha256"] == source[k].first.fetch("evidence").fetch("source_sha256") &&
        observed["line"] == source[k].first.dig("evidence", "line")
    end
    by_method = matched.to_h { |k| [k.last(3), k] }
    conflicts = []
    matched.each do |child|
      owner, singleton, name = child.last(3)
      seen = {}
      while (owner = parents[owner]) && !seen[owner]
        seen[owner] = true
        base = by_method[[owner, singleton, name]]
        next unless base

        types = [base, child].map { |k| source.fetch(k).first.fetch("evidence").fetch("type") }
        conflicts << { base:, child:, types: } unless ReaderCompatibility.accepts?(*types)
      end
    end
    # Keep the original direct result for comparison. Only join opposite
    # boolean literals, under an explicit assumption about unseen overrides.
    widened = conflicts.group_by { _1[:base] }.filter_map do |base, pairs|
      next unless pairs.all? { _1[:types].sort == %w[false true] }

      original = source.fetch(base).first.fetch("rbs")
      { base:, children: pairs.map { _1[:child] }, rbs: original.sub(/-> (?:true|false)\n/, "-> bool\n"),
        assumption: "all other implementations also return booleans" }
    end
    { matched:, unresolved: inferred - matched, conflicts:, widened: }
  end
end

# frozen_string_literal: true
# rbs_inline: enabled

require "json"
require "open3"
require "tempfile"
require_relative "results"

module Sigfactory
  # Gates instance-variable types through an external proved Lean checker when
  # SIGFACTORY_CORE_IVAR=1 is enabled (default off).
  #
  # Responsibility: serialize the checked Ruby files to a temporary JSON file,
  # invoke the executable named by SIGFACTORY_CORE_CHECKER, and keep only the
  # instance-variable types the checker accepts. Fails closed to untyped
  # whenever the checker is unavailable, exits non-zero, or refuses a variable.
  #
  # The gate only withdraws. A type stays only when the rounds decided it and
  # the checker accepts the same type; a type the checker names alone is never
  # written, because the checker proves a bound for the variable, not that the
  # rounds' other premises (the checked files, Steep's answers) hold for it.
  #
  # Boundary: does not depend on Lean at gem runtime and never ships Lean.
  module CoreIvar
    TYPE_MAP = {
      "int" => "::Integer",
      "str" => "::String",
      "nil" => "nil",
      "bool" => "bool",
      "sym" => "::Symbol",
      "float" => "::Float",
      "array" => "::Array[untyped]",
      "hash" => "::Hash[untyped, untyped]",
      "range" => "::Range[untyped]",
      "regexp" => "::Regexp"
    }.freeze #: Hash[String, String]

    # @rbs () -> Array[String]
    def self.hypotheses
      (ENV["SIGFACTORY_CORE_HYPOTHESES"] || "")
         .split(",")
         .map(&:strip)
         .reject(&:empty?)
         .uniq
    end

    # The names of the methods Rails generates from the schema, which the
    # translator classifies under `H_rails_generated`: each attribute's
    # reader, writer, and predicate, each association's reader and writer,
    # each scope, each enum value's predicate, bang, and scope, and the
    # generated methods the facts list. A name missed here is read as a
    # library call under `H_lib_ivar_frame`, so the split only names which
    # hypothesis a type stands on; it never decides whether one is typed.
    #
    # @rbs facts: Facts
    #: (Facts) -> Array[String]
    def self.rails_generated(facts)
      names = [] #: Array[String]
      facts.models.each do |model|
        (model.attributes + model.virtual_attributes).each { |a| names << a.name << "#{a.name}=" << "#{a.name}?" }
        model.aliases.each_key { |n| names << n << "#{n}=" << "#{n}?" }
        model.associations.each { |a| names << a.name << "#{a.name}=" }
        names.concat(model.scopes)
        model.enums.each do |enum|
          enum.values.each do |value|
            base = [enum.prefix, value, enum.suffix].compact.join("_")
            names << base << "#{base}?" << "#{base}!"
          end
        end
        model.generated_methods.each { |m| names << m.name }
      end
      names.uniq.sort
    end

    # Write-site types from the rounds' assignments, keyed by `path:line:@name`.
    # Omitted when untyped, empty, or conflicting at the same site (fail closed).
    #
    # @rbs assignments: Array[Results::Assignment]
    #: (Array[Results::Assignment]) -> Hash[String, String]
    def self.site_types(assignments)
      by_site = {} #: Hash[String, String?]
      assignments.each do |a|
        key = "#{a.path}:#{a.line}:#{a.name}"
        ty = a.type
        if ty.nil? || ty.empty? || ty == "untyped"
          by_site[key] = nil
        elsif by_site.key?(key)
          by_site[key] = nil unless by_site[key] == ty
        else
          by_site[key] = ty
        end
      end
      out = {} #: Hash[String, String]
      by_site.each { |k, v| out[k] = v if v }
      out
    end

    # @rbs variables: Array[Results::Variable]
    # @rbs texts: Hash[String, String]
    # @rbs hypotheses: Array[String]
    # @rbs rails_generated: Array[String]
    # @rbs site_types: Hash[String, String]
    # @rbs used_hypotheses: Hash[String, Array[String]]?
    #: (Array[Results::Variable], Hash[String, String], ?hypotheses: Array[String], ?rails_generated: Array[String], ?site_types: Hash[String, String], ?used_hypotheses: Hash[String, Array[String]]?) -> Array[Results::Variable]
    def self.gate(variables, texts, hypotheses: self.hypotheses, rails_generated: [], site_types: {}, used_hypotheses: nil)
      return variables if variables.empty?

      checker = ENV["SIGFACTORY_CORE_CHECKER"]
      if checker.nil? || checker.empty? || !File.file?(checker)
        return refuse_all(variables, "core_ivar: checker unavailable (set SIGFACTORY_CORE_CHECKER)")
      end

      allow_named = hypotheses.include?("H_checker_site")
      passed_sites = allow_named ? site_types : {} #: Hash[String, String]
      accepted, row_hyps = run_checker_with_provenance(
        checker,
        texts,
        hypotheses: hypotheses,
        rails_generated: rails_generated,
        site_types: passed_sites
      )
      return refuse_all(variables, "core_ivar: checker failed") if accepted.nil?

      variables.map do |var|
        decided = decide(var, accepted, allow_named: allow_named)
        if used_hypotheses && decided.type
          hyps = row_hyps[[decided.owner.delete_prefix("::"), decided.name]]
          if hyps && !hyps.empty?
            used_hypotheses["v:#{decided.owner}@#{decided.name.delete_prefix("@")}"] = hyps.map { "hypothesis:#{_1}" }
          end
        end
        decided
      end
    end

    # @rbs var: Results::Variable
    # @rbs accepted: Hash[[String, String], Array[String]?]
    # @rbs allow_named: bool
    #: (Results::Variable, Hash[[String, String], Array[String]?], ?allow_named: bool) -> Results::Variable
    def self.decide(var, accepted, allow_named: false)
      product = var.type
      # An untyped decision keeps its own reason: the checker cannot add a type.
      return var if product.nil?

      types = accepted[[var.owner.delete_prefix("::"), var.name]]
      return var.with(type: nil, reason: "core_ivar: refused by Lean checker") if types.nil? || types.empty?

      rbs = map_types(types, allow_named: allow_named)
      return var.with(type: nil, reason: "core_ivar: unmapped type from Lean checker") if rbs.nil?
      return var if same_members?(rbs, product)

      var.with(type: nil, reason: "core_ivar: Lean type #{rbs} differs from rounds #{product}")
    end

    # The members of a union written at the top level, so the order the
    # checker and the rounds print them in does not count, with a member wrapped
    # in parentheses opened.
    # @rbs type: String
    #: (String) -> Array[String]
    def self.members(type)
      split_top(type).flat_map { |part| (inner = parenthesized(part)) ? members(inner) : [part] }.uniq.sort
    end

    # The checker's union holds every value a reached write gives, and the leading
    # nil of an unset variable, which the Lean result leaves out. So nil on the
    # rounds' side alone is a weaker claim and stands; nil on the checker's side
    # alone means a write gives nil that the rounds' type denies.
    # @rbs lean: String
    # @rbs product: String
    #: (String, String) -> bool
    def self.same_members?(lean, product)
      ours = members(lean)
      theirs = members(product)
      return false if ours.include?("nil") && !theirs.include?("nil")

      (ours - ["nil"]) == (theirs - ["nil"])
    end

    # The text inside one pair of parentheses that wraps the whole of `part`, as
    # the checker prints an optional (`(::User | nil)`); nil when it does not.
    # @rbs part: String
    #: (String) -> String?
    def self.parenthesized(part)
      return nil unless part.start_with?("(") && part.end_with?(")")

      depth = 0
      part.each_char.with_index do |char, index|
        depth += 1 if char == "(" || char == "["
        depth -= 1 if char == ")" || char == "]"
        return nil if depth.zero? && index < part.length - 1
      end
      part[1...-1].to_s.strip
    end

    # @rbs type: String
    #: (String) -> Array[String]
    def self.split_top(type)
      parts = [] #: Array[String]
      depth = 0
      start = 0
      type.each_char.with_index do |char, index|
        case char
        when "[", "(" then depth += 1
        when "]", ")" then depth -= 1
        when "|"
          if depth.zero?
            parts << type[start...index].to_s.strip
            start = index + 1
          end
        end
      end
      parts << type[start..].to_s.strip
      parts
    end

    # @rbs variables: Array[Results::Variable]
    # @rbs reason: String
    #: (Array[Results::Variable], String) -> Array[Results::Variable]
    def self.refuse_all(variables, reason)
      variables.map { _1.type.nil? ? _1 : _1.with(type: nil, reason: reason) }
    end

    # @rbs types: Array[String]
    # @rbs allow_named: bool
    #: (Array[String], ?allow_named: bool) -> String?
    def self.map_types(types, allow_named: false)
      mapped = types.map do |t|
        if TYPE_MAP.key?(t)
          TYPE_MAP[t]
        elsif allow_named && !t.empty? && t != "untyped" && t != "unknown"
          t
        end
      end
      return nil if mapped.any?(&:nil?)

      mapped.compact.uniq.join(" | ")
    end

    # @rbs checker: String
    # @rbs texts: Hash[String, String]
    #: (String, Hash[String, String]) -> Hash[[String, String], Array[String]?]?
    def self.run_checker(checker, texts)
      accepted, = run_checker_with_provenance(checker, texts)
      accepted
    end

    # @rbs checker: String
    # @rbs texts: Hash[String, String]
    # @rbs hypotheses: Array[String]
    # @rbs rails_generated: Array[String]
    # @rbs site_types: Hash[String, String]
    #: (String, Hash[String, String], ?hypotheses: Array[String], ?rails_generated: Array[String], ?site_types: Hash[String, String]) -> [Hash[[String, String], Array[String]?]?, Hash[[String, String], Array[String]]]
    def self.run_checker_with_provenance(checker, texts, hypotheses: [], rails_generated: [], site_types: {})
      empty_hyps = {} #: Hash[[String, String], Array[String]]
      Tempfile.create(["sigfactory-core-ivar", ".json"]) do |file|
        payload = { "files" => texts } #: Hash[String, untyped]
        payload["hypotheses"] = hypotheses unless hypotheses.empty?
        payload["rails_generated"] = rails_generated unless rails_generated.empty?
        payload["site_types"] = site_types unless site_types.empty?
        file.write(JSON.generate(payload))
        file.flush
        stdout, _stderr, status = Open3.capture3(checker, file.path)
        return [nil, empty_hyps] unless status.success?

        parsed = JSON.parse(stdout)
        rows = parsed["results"]
        return [nil, empty_hyps] unless rows.is_a?(Array)

        out = {} #: Hash[[String, String], Array[String]?]
        row_hyps = {} #: Hash[[String, String], Array[String]]
        rows.each do |row|
          next unless row.is_a?(Hash)

          klass = row["klass"]
          ivar = row["ivar"]
          types = row["types"]
          next unless klass.is_a?(String) && ivar.is_a?(String)

          key = [klass.delete_prefix("::"), ivar] #: [String, String]
          out[key] = types.is_a?(Array) ? types.map(&:to_s) : nil
          prov = row["provenance"]
          if prov.is_a?(Hash) && prov["hypotheses"].is_a?(Array)
            row_hyps[key] = prov["hypotheses"].map(&:to_s)
          end
        end
        [out, row_hyps]
      end
    rescue JSON::ParserError, SystemCallError
      [nil, {}]
    end
  end
end

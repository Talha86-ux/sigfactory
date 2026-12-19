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
      ENV.fetch("SIGFACTORY_CORE_HYPOTHESES", "")
         .split(",")
         .map(&:strip)
         .reject(&:empty?)
         .uniq
    end

    # Collect Rails-generated method names from booted model facts so the
    # translator can classify them under `H_rails_generated`.
    #
    # @rbs facts: untyped
    #: (untyped) -> Array[String]
    def self.rails_generated(facts)
      return [] unless facts && facts.respond_to?(:models)

      names = [] #: Array[String]
      facts.models.each do |model|
        if model.respond_to?(:columns) && model.columns
          model.columns.each do |col|
            n = col.respond_to?(:name) ? col.name.to_s : col.to_s
            names << n << "#{n}=" << "#{n}?"
          end
        end
        if model.respond_to?(:associations) && model.associations
          model.associations.each do |assoc|
            n = assoc.respond_to?(:name) ? assoc.name.to_s : assoc.to_s
            names << n << "#{n}="
          end
        end
        %i[scopes enums generated_methods].each do |attr|
          next unless model.respond_to?(attr)

          vals = model.public_send(attr)
          next unless vals

          vals.each { |v| names << (v.respond_to?(:name) ? v.name.to_s : v.to_s) }
        end
      end
      names.uniq.sort
    end

    # @rbs variables: Array[Results::Variable]
    # @rbs texts: Hash[String, String]
    # @rbs hypotheses: Array[String]
    # @rbs rails_generated: Array[String]
    # @rbs used_hypotheses: Hash[String, Array[String]]?
    #: (Array[Results::Variable], Hash[String, String], ?hypotheses: Array[String], ?rails_generated: Array[String], ?used_hypotheses: Hash[String, Array[String]]?) -> Array[Results::Variable]
    def self.gate(variables, texts, hypotheses: self.hypotheses, rails_generated: [], used_hypotheses: nil)
      return variables if variables.empty?

      checker = ENV["SIGFACTORY_CORE_CHECKER"]
      if checker.nil? || checker.empty? || !File.file?(checker)
        return refuse_all(variables, "core_ivar: checker unavailable (set SIGFACTORY_CORE_CHECKER)")
      end

      accepted, row_hyps = run_checker_with_provenance(checker, texts, hypotheses: hypotheses, rails_generated: rails_generated)
      return refuse_all(variables, "core_ivar: checker failed") if accepted.nil?

      variables.map do |var|
        decided = decide(var, accepted)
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
    #: (Results::Variable, Hash[[String, String], Array[String]?]) -> Results::Variable
    def self.decide(var, accepted)
      product = var.type
      # An untyped decision keeps its own reason: the checker cannot add a type.
      return var if product.nil?

      types = accepted[[var.owner.delete_prefix("::"), var.name]]
      return var.with(type: nil, reason: "core_ivar: refused by Lean checker") if types.nil? || types.empty?

      rbs = map_types(types)
      return var.with(type: nil, reason: "core_ivar: unmapped type from Lean checker") if rbs.nil?
      return var if members(rbs) == members(product)

      var.with(type: nil, reason: "core_ivar: Lean type #{rbs} differs from rounds #{product}")
    end

    # The members of a union written at the top level, so the order the
    # checker and the rounds print them in does not count.
    # @rbs type: String
    #: (String) -> Array[String]
    def self.members(type)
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
      parts.uniq.sort
    end

    # @rbs variables: Array[Results::Variable]
    # @rbs reason: String
    #: (Array[Results::Variable], String) -> Array[Results::Variable]
    def self.refuse_all(variables, reason)
      variables.map { _1.type.nil? ? _1 : _1.with(type: nil, reason: reason) }
    end

    # @rbs types: Array[String]
    #: (Array[String]) -> String?
    def self.map_types(types)
      mapped = types.map { TYPE_MAP[_1] }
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
    #: (String, Hash[String, String], ?hypotheses: Array[String], ?rails_generated: Array[String]) -> [Hash[[String, String], Array[String]?]?, Hash[[String, String], Array[String]]]
    def self.run_checker_with_provenance(checker, texts, hypotheses: [], rails_generated: [])
      empty_hyps = {} #: Hash[[String, String], Array[String]]
      Tempfile.create(["sigfactory-core-ivar", ".json"]) do |file|
        payload = { "files" => texts } #: Hash[String, untyped]
        payload["hypotheses"] = hypotheses unless hypotheses.empty?
        payload["rails_generated"] = rails_generated unless rails_generated.empty?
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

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
  # instance-variable types accepted by the checker. Fails closed to untyped
  # whenever the checker is unavailable, exits non-zero, or refuses a variable.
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

    # @rbs variables: Array[Results::Variable]
    # @rbs texts: Hash[String, String]
    #: (Array[Results::Variable], Hash[String, String]) -> Array[Results::Variable]
    def self.gate(variables, texts)
      return variables if variables.empty?

      checker = ENV["SIGFACTORY_CORE_CHECKER"]
      if checker.nil? || checker.empty? || !File.file?(checker)
        return refuse_all(variables, "core_ivar: checker unavailable (set SIGFACTORY_CORE_CHECKER)")
      end

      accepted = run_checker(checker, texts)
      return refuse_all(variables, "core_ivar: checker failed") if accepted.nil?

      variables.map do |var|
        key = [var.owner.delete_prefix("::"), var.name]
        types = accepted[key]
        if types.nil? || types.empty?
          var.with(type: nil, reason: "core_ivar: refused by Lean checker")
        else
          rbs = map_types(types)
          if rbs.nil?
            var.with(type: nil, reason: "core_ivar: unmapped type from Lean checker")
          else
            var.with(type: rbs, reason: nil)
          end
        end
      end
    end

    # @rbs variables: Array[Results::Variable]
    # @rbs reason: String
    #: (Array[Results::Variable], String) -> Array[Results::Variable]
    def self.refuse_all(variables, reason)
      variables.map { _1.with(type: nil, reason: reason) }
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
      Tempfile.create(["sigfactory-core-ivar", ".json"]) do |file|
        file.write(JSON.generate({ "files" => texts }))
        file.flush
        stdout, _stderr, status = Open3.capture3(checker, file.path)
        return nil unless status.success?

        parsed = JSON.parse(stdout)
        rows = parsed["results"]
        return nil unless rows.is_a?(Array)

        out = {} #: Hash[[String, String], Array[String]?]
        rows.each do |row|
          next unless row.is_a?(Hash)

          klass = row["klass"]
          ivar = row["ivar"]
          types = row["types"]
          next unless klass.is_a?(String) && ivar.is_a?(String)

          out[[klass.delete_prefix("::"), ivar]] = types.is_a?(Array) ? types.map(&:to_s) : nil
        end
        out
      end
    rescue JSON::ParserError, SystemCallError
      nil
    end
  end
end

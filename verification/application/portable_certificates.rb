# frozen_string_literal: true

# Resolve only recorded tails. The body correspondence and method
# dispatch are trusted inputs, while result propagation is checked in Lean.
require "json"
require "rbs"

module PortableCertificates
  def self.chain(key, methods, seen = [])
    raise "Cyclic tail" if seen.include?(key)
    via = methods.fetch(key).fetch("via")
    return "(.literal true)" if via == "true"
    "(.call #{chain(via, methods, seen + [key])})"
  end

  def self.render(text, evidence)
    methods = evidence.fetch("minitest").merge(evidence.fetch("rails"))
    decls = RBS::Parser.parse_signature(text).last.group_by { _1.name.to_s }
      .transform_values { _1.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition) }
    lines = ["import AssertionPath", "open Sigfactory.AssertionPath"]
    methods.each_key do |key|
      owner = evidence.fetch("minitest").key?(key) ? "::Minitest::Assertions" : "::ActiveSupport::TestCase"
      member = decls.fetch(owner).find { _1.name.to_s == key }
      raise unless member.overloads.one?
      fn = member.overloads.first.method_type.type
      raise unless fn.required_positionals.size == methods.fetch(key).fetch("arity")
      value = fn.return_type.to_s
      raise unless %w[true false].include?(value)
      lines << "theorem claim_#{lines.size} (v : Bool) (h : Execution #{chain(key, methods)} (some v)) : v = #{value} := normal h"
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  report = JSON.parse(File.read("#{root}/portable.json"))
  File.write("#{root}/PortableChecks.lean", PortableCertificates.render(File.read("#{root}/tests.rbs"), report.fetch("assertions")))
end

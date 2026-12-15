# frozen_string_literal: true

# Check that the declared return covers every branch in the evidence.
# The evidence supplies the tree and the observed calls.

require_relative "../contracts/contract"
require "json"
require "rbs"

module BranchCertificates
  KINDS = { "::String" => ".string", "::Integer" => ".integer", "::Float" => ".float", "::Symbol" => ".symbol",
            "nil" => ".nil", "true" => ".yes", "false" => ".no", "bool" => ".bool" }.freeze

  def self.expression(tree, indexes)
    return "(.value #{KINDS.fetch(tree['result'])})" if tree.key?("result")

    key = tree.slice("argument", "variable")
    index = indexes[key] ||= indexes.size
    "(.choose #{index} #{expression(tree.fetch('yes'), indexes)} #{expression(tree.fetch('no'), indexes)})"
  end

  def self.render(emitted, observed, text)
    entries = RBS::Parser.parse_signature(text).last
    methods = entries.flat_map do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
        [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
      end
    end.to_h
    witnesses = observed.to_h { [_1.fetch("key"), _1.fetch("cases")] }
    lean = ["import BranchReturn", "open Sigfactory.BranchReturn"]
    emitted.each do |row|
      tree = row.fetch("evidence")["branches"]
      next unless tree
      key = row.fetch("key")
      raise "Missing branch conformance" unless witnesses.fetch(key).positive?
      function = methods.fetch(key.last(3)).overloads.fetch(0).method_type.type
      result = function.return_type
      alternatives = result.is_a?(RBS::Types::Union) ? result.types : [result]
      kinds = alternatives.map { KINDS.fetch(_1.to_s) }
      formula = expression(tree, {})
      arity = row.fetch("evidence").fetch("formals", []).size
      raise "Changed branch arguments" unless function.required_positionals.map { _1.type.to_s } == Array.new(arity, "top")
      allowed = "[#{kinds.join(', ')}]"
      lean << "theorem branch_#{lean.size} (choices : Nat → Bool) : covers #{allowed} (run choices #{formula}) = true :="
      lean << "  result_covered #{formula} #{allowed} (#{Contracts::Lean::DECIDED}) choices"
    end
    lean.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "sig/evidence.json")))
  runtime = JSON.parse(File.read(File.join(output, "runtime.json")))
  text = File.read(File.join(output, "sig/readers.rbs"))
  proof = BranchCertificates.render(report.fetch("emitted"), runtime.fetch("branches"), text)
  File.write(File.join(output, "BranchChecks.lean"), proof)
end

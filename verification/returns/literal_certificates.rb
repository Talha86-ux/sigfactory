# frozen_string_literal: true

require "json"
require "rbs"

output = ARGV.fetch(0)
runtime = JSON.parse(File.read("#{output}/runtime.json"))
witnesses = runtime.fetch("literals").to_h { [_1.fetch("key"), _1] }
environment = JSON.parse(File.read("#{output}/sig/evidence.json"))
declarations = RBS::Parser.parse_signature(File.read("#{output}/sig/readers.rbs")).last
methods = declarations.flat_map do |decl|
  decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
    [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
  end
end.to_h
kinds = { "::String" => ".string", "::Integer" => ".integer", "::Float" => ".float", "::Symbol" => ".symbol",
          "nil" => ".nil", "true" => ".yes", "false" => ".no", "bool" => ".bool" }
lean = ["import LiteralMethod", "open Sigfactory.LiteralMethod"]
environment.fetch("emitted").each do |row|
  evidence = row.fetch("evidence")
  next if evidence["receiver"] || evidence["branches"] || evidence["tuple"] || evidence["record"] || evidence["indexed"] || evidence.key?("projection")
  next unless evidence["formals"] || evidence["empty_body"] || evidence["flow"] || evidence["isolated_conformance"] == "literals"
  key = row.fetch("key")
  observed = witnesses.fetch(key)
  raise "Missing literal conformance" unless observed.fetch("cases").positive?
  method = methods.fetch(key.last(3)).overloads.fetch(0).method_type
  fn = method.type
  closed = method.type_params.empty? && method.block.nil? && fn.trailing_positionals.empty? &&
           !fn.rest_positionals && !fn.rest_keywords
  arity = observed.fetch("arity")
  minimum = observed.fetch("min_arity", arity)
  raise "Unverified arity for #{key}" unless closed &&
    fn.required_positionals.map { _1.type.to_s } == Array.new(minimum, "top") &&
    fn.optional_positionals.map { _1.type.to_s } == Array.new(arity - minimum, "top")
  required = observed.fetch("required_keys", [])
  optional = observed.fetch("optional_keys", [])
  raise "Unverified keywords for #{key}" unless
    fn.required_keywords.transform_keys(&:to_s).transform_values { _1.type.to_s } == required.to_h { [_1, "top"] } &&
    fn.optional_keywords.transform_keys(&:to_s).transform_values { _1.type.to_s } == optional.to_h { [_1, "top"] }
  shape = "⟨[#{required.map(&:dump).join(', ')}], [#{optional.map(&:dump).join(', ')}]⟩"
  observed_kind = kinds.fetch(observed.fetch("type"))
  declared = kinds.fetch(fn.return_type.to_s)
  lean << "theorem literal_#{lean.size} {Arg : Type} (args : List Arg) (keys : List String)"
  lean << "    (length : #{minimum} ≤ args.length ∧ args.length ≤ #{arity}) (named : acceptsKeywords #{shape} keys = true) :"
  lean << "    ∃ actual, invoke #{minimum} #{arity} #{shape} #{observed_kind} args keys = some actual ∧ compatible actual #{declared} = true :="
  lean << "  accepts_call #{minimum} #{arity} #{shape} #{observed_kind} #{declared} (by decide) args keys length named"
end
File.write("#{output}/LiteralChecks.lean", lean.join("\n") + "\n")

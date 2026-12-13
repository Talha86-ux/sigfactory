# frozen_string_literal: true

require "json"
require "rbs"

output = ARGV.fetch(0)
numeric = JSON.parse(File.read("#{output}/portable.json")).fetch("numeric")
declarations = RBS::Parser.parse_signature(File.read("#{output}/numeric.rbs")).last
lean = ["import Numeric", "open Sigfactory.Numeric"]
numeric.fetch("parsers").each do |row|
  owners = declarations.select { _1.name.to_s == "::#{row.fetch('owner')}" }
  methods = owners.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition)
  definition = methods.find { _1.name.to_s == row.fetch("method") }
  function = definition.overloads.fetch(0).method_type.type
  raise unless function.required_positionals.map { _1.type.to_s } == [row.fetch("input")] &&
               function.return_type.to_s == row.fetch("type")
  returns = row.fetch("exits").map { _1.fetch("result") }.uniq.sort
  raise unless returns == ["::Float", "nil"]
  lean << "theorem parse_#{lean.size} (t : Token) : parse t = none ↔ t = .invalid := invalid_is_absent t"
end
File.write("#{output}/NumericChecks.lean", lean.join("\n") + "\n")

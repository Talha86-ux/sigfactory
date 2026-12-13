# frozen_string_literal: true

require "json"
require "rbs"

output = ARGV.fetch(0)
report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("parameters")
lean = ["import Parameters", "open Sigfactory.Parameters"]
if report["sources"]
  declarations = RBS::Parser.parse_signature(File.read(File.join(output, "parameters.rbs"))).last
  mod = declarations.find { _1.name.to_s == "::ActionController" && !_1.members.empty? }
  aliases = mod.members.grep(RBS::AST::Declarations::TypeAlias).to_h { [_1.name.to_s, _1.type.types.map(&:to_s)] }
  expected = report.fetch("scalars") - %w[NilClass TrueClass FalseClass]
  raise "Scalar alternatives changed" unless aliases.fetch("scalar_parameter").sort == (expected.map { "::#{_1}" } + ["bool"]).sort
  raise "Raw alternatives changed" unless aliases.fetch("parameter_value").sort ==
    ["scalar_parameter", "::ActionController::Parameters", "::Array[::Object]", "nil"].sort
  klass = declarations.find { _1.name.to_s == "::ActionController::Parameters" }
  method = klass.members.find { _1.name == :expect }
  raise "Expect signature changed" unless method.overloads.map { _1.method_type.to_s } ==
    ["(::Symbol) -> ::ActionController::scalar_parameter"]
  lean << "theorem emitted_expect (source result : Input) (h : expect source = some result) :"
  lean << "    permittedScalar result = true ∧ result ≠ .null := success_has_scalar source result h"
end
File.write(File.join(output, "ParameterChecks.lean"), lean.join("\n") + "\n")

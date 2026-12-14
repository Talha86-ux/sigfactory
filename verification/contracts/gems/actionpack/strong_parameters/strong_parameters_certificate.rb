# frozen_string_literal: true

# Writes the certificate of the parameter contract for one run: a Lean file
# that hands the checker of `StrongParameters.lean` the table of scalar
# classes as the locked source lists it and the alias as the written RBS
# holds it. Lean decides whether the alias is the table's; this file only
# decodes the two sides and compares nothing of them itself.
#
# The two sides come from two places on purpose. The generator writes the
# alias from a constant of its own, and the table comes from its read of
# the source, so a class that the generator drops or changes is refused.

require "json"
require "rbs"

# The contract's own folder of a run: report.json and signature.rbs in,
# Checks.lean out.
output = ARGV.fetch(0)
report = JSON.parse(File.read(File.join(output, "report.json")))
lean = ["import StrongParameters", "open Sigfactory.StrongParameters"]
if report["sources"]
  declarations = RBS::Parser.parse_signature(File.read(File.join(output, "signature.rbs"))).last
  mod = declarations.find { _1.name.to_s == "::ActionController" && !_1.members.empty? }
  aliases = mod.members.grep(RBS::AST::Declarations::TypeAlias).to_h { [_1.name.to_s, _1.type.types.map(&:to_s)] }
  # The shape around the alias, which no theorem speaks of: where the alias
  # is used. A change here is a change of the contract, not of an app.
  raise "Raw alternatives changed" unless aliases.fetch("parameter_value").sort ==
    ["scalar_parameter", "::ActionController::Parameters", "::Array[::Object]", "nil"].sort
  klass = declarations.find { _1.name.to_s == "::ActionController::Parameters" }
  method = klass.members.find { _1.name == :expect }
  raise "Expect signature changed" unless method.overloads.map { _1.method_type.to_s } ==
    ["(::Symbol) -> ::ActionController::scalar_parameter"]
  table = report.fetch("sources").each_value.filter_map { _1["table"] }
  raise "The report holds #{table.size} tables of scalar classes" unless table.one?
  # A Lean string literal: the names are class names and RBS types, and one
  # that would need an escape is not one this file can hand over as it is.
  list = lambda do |names|
    names.each { raise "Not a plain name: #{_1.inspect}" unless _1.match?(/\A[ -~]+\z/) && !_1.match?(/["\\]/) }
    "[#{names.map { "\"#{_1}\"" }.join(", ")}]"
  end
  lean << "theorem emitted_alias : accepts #{list.call(table.first)} #{list.call(aliases.fetch("scalar_parameter"))} = true := by decide"
end
File.write(File.join(output, "Checks.lean"), lean.join("\n") + "\n")

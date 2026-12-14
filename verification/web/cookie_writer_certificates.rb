# frozen_string_literal: true

# Writes the certificate of the cookie writer contract for one run: a Lean
# file that hands the checker of `CookieWriter.lean` the class a fresh hex
# value had in the conformance and the return type as the written RBS holds
# it. Lean decides whether that return type is the string the formatter
# returns; this file only decodes the two sides and compares nothing of
# them itself.
#
# The two sides come from two places on purpose. The generator writes the
# return type from a constant of its own, and the class comes from the
# conformance, so a type that the generator drops or changes is refused.

require "json"
require "rbs"

module CookieWriterCertificates
  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    formatter = declarations.grep(RBS::AST::Declarations::Module).select { _1.name.to_s == "::SecureRandom" }
    methods = formatter.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :singleton && _1.name == :hex }
    method = methods.first
    # The shape around the return type, which no theorem speaks of: one
    # singleton method, and an optional integer argument. A change here is
    # a change of the contract, not of an app.
    raise "Changed formatter declaration" unless methods.one? && method.overloads.one? &&
      method.overloads.first.method_type.type.optional_positionals.map { _1.type.to_s } == ["::Integer?"]
    results = report.fetch("hex")
    # The class a legacy signed value kept. The model uses it to refuse an
    # unconditional string for the cookie, and the written RBS does not
    # state that class.
    raise "Changed observed legacy cookie type" unless results["legacy_class"] == "Integer"
    lines = results.fetch("lengths").each_with_index.map do |row, index|
      bytes, length = row.values_at("bytes", "length")
      raise "Unexpected hex lengths" unless [bytes, length].all? { _1.is_a?(Integer) && _1 >= 0 }
      "theorem hex_length_#{index} : (hexDigits (List.replicate #{bytes} 0)).length = #{length} := by decide"
    end
    observed = results.fetch("fresh_class")
    written = method.overloads.first.method_type.type.return_type.to_s
    [observed, written].each { raise "Not a plain name: #{_1.inspect}" unless _1.match?(/\A[ -~]*\z/) && !_1.match?(/["\\]/) }
    lines << "theorem emitted_hex : accepts \"#{observed}\" \"#{written}\" = true := by decide"
    lines
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("cookie_writers")
  lines = ["import CookieWriter", "open Sigfactory.CookieWriter"]
  lines.concat(CookieWriterCertificates.render(report, File.read(File.join(output, "formatter.rbs")))) if report["hex"]
  File.write(File.join(output, "CookieWriterChecks.lean"), lines.join("\n") + "\n")
end

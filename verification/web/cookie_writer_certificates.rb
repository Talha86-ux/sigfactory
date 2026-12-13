# frozen_string_literal: true

require "json"
require "rbs"

module CookieWriterCertificates
  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    formatter = declarations.grep(RBS::AST::Declarations::Module).select { _1.name.to_s == "::SecureRandom" }
    methods = formatter.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :singleton && _1.name == :hex }
    raise "Changed formatter declaration" unless methods.one? && methods.first.overloads.one? &&
      methods.first.overloads.first.method_type.to_s == "(?::Integer?) -> ::String"
    results = report.fetch("hex")
    raise "Changed observed cookie types" unless results.values_at("fresh_class", "legacy_class") == %w[String Integer]
    results.fetch("lengths").each_with_index.map do |row, index|
      bytes, length = row.values_at("bytes", "length")
      raise "Unexpected hex lengths" unless [bytes, length].all? { _1.is_a?(Integer) && _1 >= 0 }
      "theorem hex_length_#{index} : (hexDigits (List.replicate #{bytes} 0)).length = #{length} := by decide"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("cookie_writers")
  lines = ["import CookieWriter", "open Sigfactory.CookieWriter"]
  lines.concat(CookieWriterCertificates.render(report, File.read(File.join(output, "formatter.rbs")))) if report["hex"]
  File.write(File.join(output, "CookieWriterChecks.lean"), lines.join("\n") + "\n")
end

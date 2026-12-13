# frozen_string_literal: true

require "json"
require "rbs"

module RedirectCertificates
  def self.method_shapes(declarations, owner, name)
    owner_declarations = declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == owner }
    methods = owner_declarations.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).
      select { _1.kind == :instance && _1.name == name }
    raise "Missing or ambiguous redirect method" unless methods.one?
    methods.first.overloads.map { _1.method_type.to_s }.sort
  end

  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    if report.fetch("controller")
      actual = method_shapes(declarations, "::ActionController::Base", :redirect_to)
      expected = ["(::String, ?status: redirect_status) -> ::Integer", "(::String, { status: redirect_status }) -> ::Integer"]
      raise "Changed redirect method" unless actual == expected.sort
    end
    if report.fetch("integration")
      actual = method_shapes(declarations, "::ActionDispatch::IntegrationTest", :assert_redirected_to)
      expected = ["(redirect_match, ?::String?) -> true", "(redirect_match, status: redirect_status) -> true",
        "(redirect_match, { status: redirect_status }, ?::String?) -> true"]
      raise "Changed redirect assertion" unless actual == expected.sort
    end
    observations = report.fetch("observations")
    rows = observations.fetch("redirects") + [observations.fetch("instrumented")]
    rows.each_with_index.flat_map do |row, index|
      code, status, confirmations, doubled, default = row.values_at("result", "status", "confirmations", "double_render", "default_assertion")
      raise "Unexpected redirect evidence" unless [code, status].all? { _1.is_a?(Integer) && _1 >= 0 } &&
        confirmations == [true, true, true] && doubled && [true, false].include?(default)
      ["theorem redirect_result_#{index} : redirect false \"/records\" #{status} = some (#{code}, ⟨#{status}, \"/records\", \"\"⟩) := by decide",
        "theorem redirect_default_#{index} : assertion #{status} none true = #{default} := by decide",
        "theorem redirect_exact_#{index} : assertion #{status} (some #{status}) true = true := by decide"]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("redirects")
  lines = ["import Redirect", "open Railscan.Redirect"]
  lines.concat(RedirectCertificates.render(report, File.read(File.join(output, "redirects.rbs")))) if report["observations"]
  File.write(File.join(output, "RedirectChecks.lean"), lines.join("\n") + "\n")
end

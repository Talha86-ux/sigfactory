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
      keywords = "?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped]"
      expected = ["(::String, #{keywords}) -> ::Integer", "(::String, redirect_options) -> ::Integer"]
      destinations = report["destinations"] || []
      unless destinations.empty?
        expected << "(redirect_route, #{keywords}) -> ::Integer"
        expected << "(redirect_route, redirect_options) -> ::Integer"
        alias_decl = declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == "::ActionController::Base" }.
          flat_map(&:members).grep(RBS::AST::Declarations::TypeAlias).find { _1.name.to_s == "redirect_route" }
        raise "Changed symbol destinations" unless alias_decl && alias_decl.type.to_s == destinations.map { ":#{_1}" }.join(" | ")
      end
      options = declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == "::ActionController::Base" }.flat_map(&:members).
        grep(RBS::AST::Declarations::TypeAlias).find { _1.name.to_s == "redirect_options" }
      expected_options = "{ ?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped] }"
      raise "Changed redirect options" unless options && options.type.to_s == expected_options
      raise "Changed redirect method" unless actual == expected.sort
    end
    if report.fetch("integration")
      actual = method_shapes(declarations, "::ActionDispatch::IntegrationTest", :assert_redirected_to)
      expected = ["(redirect_match, ?::String?) -> true", "(redirect_match, status: redirect_status) -> true",
        "(redirect_match, { status: redirect_status }, ?::String?) -> true"]
      raise "Changed redirect assertion" unless actual == expected.sort
    end
    observations = report.fetch("observations")
    symbols = observations.fetch("symbols")
    raise "Unexpected symbol redirect evidence" unless symbols.values_at("known", "required", "missing") == [true, true, true]
    flashes = observations.fetch("flash")
    raise "Unexpected flash evidence" unless flashes.values_at("notice", "alert", "flash", "ignored", "external") == [true, true, true, true, true]
    flash_proofs = ['theorem flash_keys_leave_response : responseKeys defaultFlashTypes ["notice", "alert", "flash", "status"] = ["status"] := by decide',
      'theorem unknown_key_stays_response : responseKeys defaultFlashTypes ["message"] = ["message"] := by decide']
    rows = observations.fetch("redirects") + [observations.fetch("instrumented")]
    destinations = report["destinations"] || []
    symbol_proofs = []
    unless destinations.empty?
      listed = destinations.map { "\"#{_1}\"" }.join(", ")
      symbol_proofs << "theorem app_symbol_is_named_url : namedUrl [#{listed}] \"#{destinations.first}\" = some \"#{destinations.first}_url\" := by decide"
      symbol_proofs << "theorem app_unknown_symbol_is_refused : namedUrl [#{listed}] \"not_a_route\" = none := by decide"
      if (refused = report["refused_symbol"])
        symbol_proofs << "theorem app_required_route_is_not_a_symbol : namedUrl [#{listed}] \"#{refused}\" = none := by decide"
      end
    end
    flash_proofs + symbol_proofs + rows.each_with_index.flat_map do |row, index|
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
  lines = ["import Redirect", "open Sigfactory.Redirect"]
  lines.concat(RedirectCertificates.render(report, File.read(File.join(output, "redirects.rbs")))) if report["observations"]
  File.write(File.join(output, "RedirectChecks.lean"), lines.join("\n") + "\n")
end

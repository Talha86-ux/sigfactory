# frozen_string_literal: true

# Writes the certificate of the redirect contract for one run: a Lean file
# that hands the checkers of `Redirect.lean` what the written RBS says of
# a redirect and what the run observed. Lean decides whether the two agree;
# this file decodes the two sides and compares none of the types itself.
#
# The two sides come from different places on purpose. The generator derives
# the alias of symbols from the route conformance's rows with a rule of its
# own in Ruby, and keeps the result in the report as `destinations`. Lean
# applies its own rule to the rows themselves and compares the result with
# the alias decoded from the written RBS, so a symbol that the generator
# drops, or a rule that drifts, is refused also when `destinations` lost the
# same symbol. The keywords are checked against the flash types as the locked
# source adds them, and not against the generator's own literal.
#
# What stays in Ruby is the shape around those types: the positional
# parameters and the result of each overload of `redirect_to` and of
# `assert_redirected_to`. The contract writes them from a literal of its own,
# and no observation of the run decides them.

require "json"
require "rbs"

module RedirectCertificates
  def self.members(declarations, owner)
    declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == owner }.flat_map(&:members)
  end

  def self.method_types(declarations, owner, name)
    methods = members(declarations, owner).grep(RBS::AST::Members::MethodDefinition).
      select { _1.kind == :instance && _1.name == name }
    raise "Missing or ambiguous redirect method" unless methods.one?
    methods.first.overloads.map(&:method_type)
  end

  # A Lean string literal: the names are helper names and RBS types, and one
  # that would need an escape is not one this file can hand over as it is.
  def self.literal(text)
    raise "Not a plain name: #{text.inspect}" unless text.match?(/\A[^"\\[:cntrl:]]*\z/)
    "\"#{text}\""
  end

  def self.list(items) = "[#{items.map { literal(_1) }.join(", ")}]"

  # The keywords of one overload or of one options hash, as Lean holds them:
  # a name, whether it is optional, and the type as RBS prints it.
  def self.keywords(required, optional)
    required.map { |name, type| [name.to_s, false, type.to_s] } + optional.map { |name, type| [name.to_s, true, type.to_s] }
  end

  def self.keyword_list(rows)
    "[#{rows.map { |name, optional, type| "⟨#{literal(name)}, #{optional}, #{literal(type)}⟩" }.join(", ")}]"
  end

  # The positional parameters and the result of an overload, written with
  # its keywords left out, and the keywords on their own.
  def self.split(method_type)
    function = method_type.type
    unless function.is_a?(RBS::Types::Function) && function.optional_positionals.empty? && function.rest_positionals.nil? &&
        function.trailing_positionals.empty? && function.rest_keywords.nil? && method_type.block.nil?
      raise "Changed redirect method"
    end
    rows = keywords(function.required_keywords.transform_values(&:type), function.optional_keywords.transform_values(&:type))
    shape = "(#{function.required_positionals.map { _1.type.to_s }.join(", ")}#{rows.empty? ? "" : ", keywords"}) -> #{function.return_type}"
    [shape, rows]
  end

  # The symbols of a union of symbol literals.
  def self.symbols(type)
    (type.is_a?(RBS::Types::Union) ? type.types : [type]).map do |member|
      raise "Not a symbol destination" unless member.is_a?(RBS::Types::Literal) && member.literal.is_a?(Symbol)
      member.literal.to_s
    end
  end

  # The path helpers the route conformance observed, with the number of parts
  # each requires and whether the contract left it untyped.
  def self.helpers(routes)
    observation = routes && routes["observation"]
    return [] unless observation && observation["paths"]
    unresolved = observation["unresolved_helpers"] || {}
    observation.fetch("paths").map { |row| [row.fetch("name"), row.fetch("required").size, unresolved.key?(row.fetch("name"))] }
  end

  def self.controller_proofs(declarations, routes, flash_types)
    signatures = members(declarations, "::ActionController::Base")
    aliases = signatures.grep(RBS::AST::Declarations::TypeAlias).to_h { [_1.name.to_s, _1.type] }
    options = aliases["redirect_options"]
    raise "Changed redirect options" unless options.is_a?(RBS::Types::Record)
    route = aliases["redirect_route"]
    shapes = method_types(declarations, "::ActionController::Base", :redirect_to).map { split(_1) }
    expected = ["(::String, keywords) -> ::Integer", "(::String, redirect_options) -> ::Integer"]
    expected.push("(redirect_route, keywords) -> ::Integer", "(redirect_route, redirect_options) -> ::Integer") if route
    raise "Changed redirect method" unless shapes.map(&:first).sort == expected.sort
    written = keywords(options.fields, options.optional_fields)
    proofs = ([written] + shapes.map(&:last).reject(&:empty?)).each_with_index.map do |rows, index|
      "theorem emitted_keywords_#{index} : acceptsKeywords #{list(flash_types)} #{keyword_list(rows)} = true := by decide"
    end
    rows = helpers(routes).map { |name, required, unresolved| "⟨#{literal(name)}, #{required}, #{unresolved}⟩" }
    proofs << "theorem emitted_symbols : acceptsSymbols [#{rows.join(", ")}] #{list(route ? symbols(route) : [])} = true := by decide +kernel"
  end

  def self.render(report, signature, routes = nil)
    declarations = RBS::Parser.parse_signature(signature).last
    observations = report.fetch("observations")
    tables = observations.fetch("sources").each_value.filter_map { _1["flash_types"] }
    raise "The report holds #{tables.size} tables of flash types" unless tables.one?
    flash_types = tables.first
    proofs = []
    proofs.concat(controller_proofs(declarations, routes, flash_types)) if report.fetch("controller")
    if report.fetch("integration")
      actual = method_types(declarations, "::ActionDispatch::IntegrationTest", :assert_redirected_to).map(&:to_s).sort
      expected = ["(redirect_match, ?::String?) -> true", "(redirect_match, status: redirect_status) -> true",
        "(redirect_match, { status: redirect_status }, ?::String?) -> true"]
      raise "Changed redirect assertion" unless actual == expected.sort
    end
    symbols = observations.fetch("symbols")
    raise "Unexpected symbol redirect evidence" unless symbols.values_at("known", "required", "missing") == [true, true, true]
    flashes = observations.fetch("flash")
    raise "Unexpected flash evidence" unless flashes.values_at("notice", "alert", "flash", "ignored", "external") == [true, true, true, true, true]
    flash_proofs = ["theorem flash_keys_leave_response : responseKeys #{list(flash_types)} [\"notice\", \"alert\", \"flash\", \"status\"] = [\"status\"] := by decide",
      "theorem unknown_key_stays_response : responseKeys #{list(flash_types)} [\"message\"] = [\"message\"] := by decide"]
    rows = observations.fetch("redirects") + [observations.fetch("instrumented")]
    flash_proofs + proofs + rows.each_with_index.flat_map do |row, index|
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
  portable = JSON.parse(File.read(File.join(output, "portable.json")))
  report = portable.fetch("redirects")
  lines = ["import Redirect", "open Sigfactory.Redirect"]
  lines.concat(RedirectCertificates.render(report, File.read(File.join(output, "redirects.rbs")), portable["routes"])) if report["observations"]
  File.write(File.join(output, "RedirectChecks.lean"), lines.join("\n") + "\n")
end

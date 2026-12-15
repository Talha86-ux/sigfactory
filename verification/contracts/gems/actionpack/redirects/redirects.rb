# frozen_string_literal: true

# The contract of `redirect_to` in a controller: it takes a string, a
# named route with no required parts, or a Hash of URL options, a status,
# the flash types Rails adds, `flash:`, and `allow_other_host:`, and
# returns the status it gave the response. Keywords with no URL before
# them are the Hash of URL options. README.md beside this file says what it stands on.
#
# Boundary: this file reads the locked source, the routes and the
# parameter contract of the stages before, and what the conformance saw,
# and writes signatures. It loads no gem of the application;
# redirects_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class Redirects < Contract
    about "redirect_to in a controller: a string, a named route, or URL options, a status, and the flash keys Rails adds, returning the status."
    after "cookie_writers"

    stands_on "actionpack",
      "lib/action_controller/base.rb" => ["include Redirecting", "include Flash", "include Instrumentation"],
      "lib/action_controller/metal.rb" => ['delegate :status=, to: "@_response"', 'delegate :location=, to: "@_response"'],
      "lib/action_controller/metal/redirecting.rb" => [
        "def redirect_to(options = {}, response_options = {})", "raise AbstractController::DoubleRenderError if response_body",
        "proposed_status = _extract_redirect_to_status(options, response_options)", 'self.response_body = ""',
        "self.status        = proposed_status", "ActionDispatch::Response.rack_status_code(response_options[:status])",
        "allow_other_host = response_options.delete(:allow_other_host)", "url_for(options)",
        "if options.is_a?(Hash) && options.key?(:status)", "ActionDispatch::Response.rack_status_code(options.delete(:status))",
        "elsif response_options.key?(:status)"
      ],
      "lib/action_controller/metal/instrumentation.rb" => [
        'ActiveSupport::Notifications.instrument("redirect_to.action_controller", request: request) do |payload|',
        "result = super", "payload[:status]   = response.status", "result"
      ],
      "lib/action_dispatch/routing/url_for.rb" => ["when Symbol", "HelperMethodBuilder.url.handle_string_call self, options",
        "when Hash, ActionController::Parameters", "merged_url_options = options.to_h.symbolize_keys.reverse_merge!(url_options)"],
      "lib/action_dispatch/routing/polymorphic_routes.rb" => [
        "def handle_string_call(target, str)", "target.public_send get_method_for_string str",
        '"#{prefix}#{str}_#{suffix}"'
      ],
      "lib/action_dispatch/http/response.rb" => ["def status=(status)", "@status = Response.rack_status_code(status)"]
    # The evidence keeps the flash types as this read of the source gives
    # them: the certificate hands them to Lean beside the keywords of the
    # written RBS, so the two sides of that check do not come from the one
    # list the contract writes from.
    stands_on "actionpack", "lib/action_controller/metal/flash.rb" => ["add_flash_types(:alert, :notice)",
      "if type = response_options_and_flash.delete(flash_type)", "flash[flash_type] = type",
      "if other_flashes = response_options_and_flash.delete(:flash)", "flash.update(other_flashes)",
      "super(options, response_options_and_flash)"] do |source|
      types = flash_types(source)
      { flash_types: types } if types
    end
    stands_on "activesupport",
      "lib/active_support/notifications.rb" => [["instrumenter.instrument(name, payload) { yield payload if block_given? }", "instrumenter.instrument(name, payload, &block)"]],
      # Rails 8.2 puts a NullInstrumenter with the same two lines first in the file.
      "lib/active_support/notifications/instrumenter.rb" => [
        "ActiveSupport::Notifications::Instrumenter#instrument: def instrument(name, payload = {})",
        "ActiveSupport::Notifications::Instrumenter#instrument: yield payload if block_given?"
      ]
    stands_on "rack", "lib/rack/utils.rb" => ["def status_code(status)", "SYMBOL_TO_STATUS_CODE.fetch(status) do"]
    at_run_time "ActionController::Base._flash_types",
      guarded: "[:alert, :notice], the two keys the contract types; no contract is given when a file of the app calls add_flash_types"
    at_run_time "Rack::Utils::SYMBOL_TO_STATUS_CODE",
      free: "the contract takes any Symbol or Integer as a status and types no entry of the table; an unknown symbol raises, which a type does not say"
    at_run_time "Rack::Utils::OBSOLETE_SYMBOLS_TO_STATUS_CODES", free: "an obsolete symbol is a Symbol, and the contract takes any Symbol"
    at_run_time "Rack::Utils::OBSOLETE_SYMBOL_MAPPINGS", free: "it names the new symbol in a warning and changes no result"
    # It runs redirect_to in a controller of the booted application.
    observed_by "redirects_conformance"
    assumes "ordinary controller response state and Rails redirect dispatch", "only the flash types Rails adds"

    FLASH = "lib/action_controller/metal/flash.rb"

    # The flash types as the locked source adds them, or nil when the source
    # does not add them in one call of plain symbols.
    def self.flash_types(source)
      calls = source.lines.filter_map { _1[/\A\s*add_flash_types\(((?::\w+,\s*)*:\w+)\)\s*\z/, 1] }
      calls.one? ? calls.first.scan(/:(\w+)/).flatten : nil
    end

    # A symbol redirect calls that route's url helper with no arguments, so
    # only a named route the conformance typed with no required parts is a
    # destination. A route left untyped, or one that needs a part, is not:
    # Rails would call the helper anyway and raise, and this contract does
    # not guess that call.
    def self.symbol_destinations(routes)
      observation = routes&.[](:observation)
      return [] unless observation&.[]("paths")
      unresolved = observation["unresolved_helpers"] || {}
      observation.fetch("paths").filter_map { |row|
        name = row.fetch("name")
        next unless name.end_with?("_path") && row.fetch("required").empty? && !unresolved.key?(name)
        stem = name.delete_suffix("_path")
        stem if stem.match?(/\A[a-z_]\w*\z/)
      }.uniq.sort
    end

    # One route that needs a part, so a symbol of its name is not a destination.
    def self.refused_symbol(routes, destinations)
      observation = routes&.[](:observation)
      return nil unless observation&.[]("paths")
      observation.fetch("paths").each do |row|
        name = row.fetch("name")
        next unless name.end_with?("_path") && !row.fetch("required").empty?
        stem = name.delete_suffix("_path")
        return stem if stem.match?(/\A[a-z_]\w*\z/) && !destinations.include?(stem)
      end
      nil
    end

    # The path helpers the route conformance observed, with the number of
    # parts each requires and whether the route contract left it untyped,
    # for Lean to apply its own rule to.
    def self.helpers(routes)
      observation = routes&.[](:observation)
      return [] unless observation&.[]("paths")
      unresolved = observation["unresolved_helpers"] || {}
      observation.fetch("paths").map { |row| { name: row.fetch("name"), required: row.fetch("required").size, unresolved: unresolved.key?(row.fetch("name")) } }
    end

    def self.write(page)
      page.stop("no matching controller sources") unless page.wrote("strong_parameters")
      # A controller that adds flash types takes more keys than the two Rails adds.
      page.stop("a file of the application calls add_flash_types") if page.files.any? { |_, text| text.match?(/\badd_flash_types\b/) }
      seen = page.observed
      raise "Symbol redirect dispatch changed" unless seen.fetch("symbols").values_at("known", "required", "missing") == [true, true, true]
      raise "Unexpected flash evidence" unless seen.fetch("flash").values_at("notice", "alert", "flash", "ignored", "external") == [true] * 5
      raise "URL options dispatch changed" unless seen.fetch("urls") == URLS
      routes = page.report[:contracts][:routes]
      destinations = symbol_destinations(routes)
      keywords = "?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped]"
      lines = ["(::String, #{keywords}) -> ::Integer", "(::String, redirect_options) -> ::Integer"]
      lines << "(redirect_route, #{keywords}) -> ::Integer" unless destinations.empty?
      lines << "(redirect_route, redirect_options) -> ::Integer" unless destinations.empty?
      # URL options: a Hash before the response options, or keywords alone,
      # which Ruby hands over as that Hash. A flash type among them is a
      # part of the URL, so the keywords alone take any name.
      lines.push("(redirect_url, #{keywords}) -> ::Integer", "(redirect_url, redirect_options) -> ::Integer", "(**untyped) -> ::Integer")
      body = +""
      body << "  type redirect_route = #{destinations.map { ":#{_1}" }.join(" | ")}\n" unless destinations.empty?
      body << "  def redirect_to: #{lines.join("\n                 | ")}\n"
      page.add(<<~RBS)
        class ::ActionController::Base
          type redirect_status = ::Integer | ::Symbol
          type redirect_url = ::Hash[::Symbol | ::String, untyped]
          type redirect_options = { ?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped] }
        #{body.chomp}
        end
      RBS
      page.note(destinations:, refused_symbol: refused_symbol(routes, destinations), helpers: helpers(routes))
      page.note(destination_rule: "a symbol destination is a named route with no required parts") unless destinations.empty?
    end

    NONE = "Ruby::UnresolvedOverloading"
    # What the conformance must see of URL options: keywords alone go to
    # url_for with the status taken out of them and a flash type left in
    # the URL, and a Hash before the response options takes the flash
    # types from those, and its own status first.
    URLS = { "keywords" => [303, 303, "http://test.host/records/1?notice=saved", nil],
             "hash" => [303, 303, "http://test.host/records/2", "saved"], "status" => [307, 307] }.freeze

    def self.examples(probe, report)
      probe.inherits "::ActionController::Base"
      destinations = report.fetch("destinations")
      # A symbol overload makes a value that matches none of them
      # unresolved, where a string-only method reports an argument mismatch.
      mismatch = destinations.empty? ? "Ruby::ArgumentTypeMismatch" : NONE
      probe.accepts 'redirect_to("/records")', as: "::Integer"
      probe.accepts 'redirect_to("/records", status: :see_other)', as: "::Integer"
      probe.accepts 'redirect_to("/records", { status: 307 })', as: "::Integer"
      probe.refuses 'redirect_to("/records")', as: "::String"
      probe.refuses "redirect_to(1)", as: "::Integer", because: mismatch
      probe.accepts 'redirect_to("/records", notice: "Saved", alert: nil, flash: { id: 1 }, allow_other_host: true)', as: "::Integer"
      probe.accepts 'redirect_to("/records", { notice: "Saved", status: :see_other })', as: "::Integer"
      probe.refuses 'redirect_to("/records", message: "Saved")', as: "::Integer", because: mismatch
      probe.refuses 'redirect_to("/records", flash: "Saved")', as: "::Integer", because: NONE
      probe.accepts 'redirect_to(action: :show, id: 1)', as: "::Integer"
      probe.accepts 'redirect_to({ action: :show, id: 1 }, notice: "Saved")', as: "::Integer"
      probe.refuses 'redirect_to({ action: :show }, message: "Saved")', as: "::Integer", because: NONE
      probe.accepts 'redirect_to({ "action" => "show" })', as: "::Integer"
      probe.refuses "redirect_to({ 1 => 2 })", as: "::Integer", because: NONE
      return if destinations.empty?
      symbol = destinations.first
      probe.accepts "redirect_to(:#{destinations.last})", as: "::Integer" if destinations.last != symbol
      probe.accepts "redirect_to(:#{symbol})", as: "::Integer"
      probe.refuses "redirect_to(:not_a_route)", as: "::Integer", because: NONE
      probe.refuses "redirect_to(:#{symbol}, message: \"Saved\")", as: "::Integer", because: NONE
      refused = report["refused_symbol"]
      probe.refuses "redirect_to(:#{refused})", as: "::Integer", because: NONE if refused
    end

    def self.certify(lean, report, signatures)
      flash_types = report.fetch("sources").fetch(FLASH).fetch("flash_types")
      types = lean.words(flash_types)
      lean.state "responseKeys #{types} #{lean.words(%w[notice alert flash status])} = #{lean.words(%w[status])}", by: "by decide",
        about: "The flash takes its types and flash, and the response gets the status."
      lean.state "responseKeys #{types} #{lean.words(%w[message])} = #{lean.words(%w[message])}", by: "by decide",
        about: "A key Rails does not know stays with the response, which drops it."
      members = signatures.members("ActionController::Base")
      aliases = members.grep(RBS::AST::Declarations::TypeAlias).to_h { [_1.name.to_s, _1.type] }
      options = aliases["redirect_options"]
      raise "Changed redirect options" unless options.is_a?(RBS::Types::Record)
      raise "Changed URL options" unless aliases["redirect_url"].to_s == "::Hash[::Symbol | ::String, untyped]"
      route = aliases["redirect_route"]
      definitions = signatures.methods("ActionController::Base", :redirect_to, kind: :instance)
      raise "Missing or ambiguous redirect method" unless definitions.one?
      shapes = definitions.first.overloads.map { split(_1.method_type) }
      # What stays in Ruby is the shape around the types: the positional
      # parameters and the result of each overload, which the contract
      # writes from a literal of its own and no observation decides.
      expected = ["(::String, keywords) -> ::Integer", "(::String, redirect_options) -> ::Integer",
        "(redirect_url, keywords) -> ::Integer", "(redirect_url, redirect_options) -> ::Integer", "(**untyped) -> ::Integer"]
      expected.push("(redirect_route, keywords) -> ::Integer", "(redirect_route, redirect_options) -> ::Integer") if route
      raise "Changed redirect method" unless shapes.map(&:first).sort == expected.sort
      ([rows(options.fields, options.optional_fields)] + shapes.map(&:last).reject(&:empty?)).each do |written|
        keywords = written.map { |name, held, type| lean.record(name: lean.word(name), optional: held, type: lean.word(type)) }
        lean.decide "acceptsKeywords", types, lean.list(keywords), about: "The keywords of a redirect, against the flash types of the locked source."
      end
      rows = report.fetch("helpers").map { lean.record(name: lean.word(_1.fetch("name")), required: _1.fetch("required"), unresolved: _1.fetch("unresolved")) }
      lean.state "acceptsSymbols #{lean.list(rows)} #{lean.words(route ? symbols(route) : [])} = true", by: "by decide +kernel",
        about: "The symbols of the written alias are the routes the route conformance observed with no required part."
      seen = report.fetch("observations")
      (seen.fetch("redirects") + [seen.fetch("instrumented")]).each do |row|
        lean.decide "checkRedirect", Integer(row.fetch("status")), Integer(row.fetch("result")), about: "One redirect the conformance ran."
      end
    end

    class << self
      # The keywords of one overload or of one options hash, as Lean holds
      # them: a name, whether it is optional, and the type as RBS prints it.
      def rows(required, optional)
        required.map { |name, type| [name.to_s, false, type.to_s] } + optional.map { |name, type| [name.to_s, true, type.to_s] }
      end

      # The positional parameters and the result of an overload, written
      # with its keywords left out, and the keywords as Lean holds them.
      # The overload of keywords alone is the Hash of URL options, and has
      # no keyword for Lean.
      def split(method_type)
        function = method_type.type
        if function.is_a?(RBS::Types::Function) && function.rest_keywords && function.required_positionals.empty? &&
            function.optional_positionals.empty? && function.rest_positionals.nil? && function.trailing_positionals.empty? &&
            function.required_keywords.empty? && function.optional_keywords.empty? && method_type.block.nil?
          return ["(**#{function.rest_keywords.type}) -> #{function.return_type}", []]
        end
        unless function.is_a?(RBS::Types::Function) && function.optional_positionals.empty? && function.rest_positionals.nil? &&
            function.trailing_positionals.empty? && function.rest_keywords.nil? && method_type.block.nil?
          raise "Changed redirect method"
        end
        written = rows(function.required_keywords.transform_values(&:type), function.optional_keywords.transform_values(&:type))
        shape = "(#{function.required_positionals.map { _1.type.to_s }.join(", ")}#{written.empty? ? "" : ", keywords"}) -> #{function.return_type}"
        [shape, written]
      end

      # The symbols of a union of symbol literals.
      def symbols(type)
        (type.is_a?(RBS::Types::Union) ? type.types : [type]).map do |member|
          raise "Not a symbol destination" unless member.is_a?(RBS::Types::Literal) && member.literal.is_a?(Symbol)
          member.literal.to_s
        end
      end
    end
  end
end

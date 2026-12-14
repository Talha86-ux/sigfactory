# frozen_string_literal: true

require_relative "portable_parameters"

module PortableRedirects
  OBSERVED_BY = %w[redirect_conformance].freeze
  RUN_TIME_VALUES = {
    "ActionController::Base._flash_types" =>
      "guarded: [:alert, :notice], the two keys the contract types; no contract is given when a file of the app calls add_flash_types",
    "Rack::Utils::SYMBOL_TO_STATUS_CODE" =>
      "free: the contract takes any Symbol or Integer as a status and types no entry of the table; an unknown symbol raises, which a type does not say",
    "Rack::Utils::OBSOLETE_SYMBOLS_TO_STATUS_CODES" => "free: an obsolete symbol is a Symbol, and the contract takes any Symbol",
    "Rack::Utils::OBSOLETE_SYMBOL_MAPPINGS" => "free: it names the new symbol in a warning and changes no result"
  }.freeze
  MARKERS = {
    "actionpack" => {
      "lib/action_controller/base.rb" => ["include Redirecting", "include Flash", "include Instrumentation"],
      "lib/action_controller/metal.rb" => ['delegate :status=, to: "@_response"', 'delegate :location=, to: "@_response"'],
      "lib/action_controller/metal/redirecting.rb" => [
        "def redirect_to(options = {}, response_options = {})", "raise AbstractController::DoubleRenderError if response_body",
        "proposed_status = _extract_redirect_to_status(options, response_options)", 'self.response_body = ""',
        "self.status        = proposed_status", "ActionDispatch::Response.rack_status_code(response_options[:status])",
        "allow_other_host = response_options.delete(:allow_other_host)", "url_for(options)"
      ],
      "lib/action_controller/metal/flash.rb" => ["add_flash_types(:alert, :notice)",
        "if type = response_options_and_flash.delete(flash_type)", "flash[flash_type] = type",
        "if other_flashes = response_options_and_flash.delete(:flash)", "flash.update(other_flashes)",
        "super(options, response_options_and_flash)"],
      "lib/action_controller/metal/instrumentation.rb" => [
        'ActiveSupport::Notifications.instrument("redirect_to.action_controller", request: request) do |payload|',
        "result = super", "payload[:status]   = response.status", "result"
      ],
      "lib/action_dispatch/routing/url_for.rb" => ["when Symbol", "HelperMethodBuilder.url.handle_string_call self, options"],
      "lib/action_dispatch/routing/polymorphic_routes.rb" => [
        "def handle_string_call(target, str)", "target.public_send get_method_for_string str",
        '"#{prefix}#{str}_#{suffix}"'
      ],
      "lib/action_dispatch/http/response.rb" => ["def status=(status)", "@status = Response.rack_status_code(status)"],
      "lib/action_dispatch/testing/assertions/response.rb" => [
        "def assert_redirected_to(url_options = {}, options = {}, message = nil)", "assert_response(status, message)",
        "return true if url_options === @response.location", "assert_operator redirect_expected, :===, redirect_is, message"
      ]
    },
    "activesupport" => {
      "lib/active_support/notifications.rb" => [["instrumenter.instrument(name, payload) { yield payload if block_given? }", "instrumenter.instrument(name, payload, &block)"]],
      # Rails 8.2 puts a NullInstrumenter with the same two lines first in the file.
      "lib/active_support/notifications/instrumenter.rb" => [
        "ActiveSupport::Notifications::Instrumenter#instrument: def instrument(name, payload = {})",
        "ActiveSupport::Notifications::Instrumenter#instrument: yield payload if block_given?"
      ]
    },
    "rack" => {
      "lib/rack/utils.rb" => ["def status_code(status)", "SYMBOL_TO_STATUS_CODE.fetch(status) do"],
      "lib/rack/response.rb" => ["def redirection?;         status >= 300 && status < 400;        end"]
    }
  }.freeze

  ASSERTION_MARKERS = {
    "minitest" => { "lib/minitest/assertions.rb" => ["def assert test, msg = nil", "true",
      "def assert_operator o1, op, o2 = UNDEFINED, msg = nil", "assert o1.__send__(op, o2), msg"] }
  }.freeze

  # The flash types as the locked source adds them, or nil when the source
  # does not add them in one call of plain symbols. The certificate hands this
  # list to Lean beside the keywords of the written RBS, so the two sides of
  # that check do not come from the one list the generator writes from.
  def self.flash_types(source)
    calls = source.lines.filter_map { _1[/\A\s*add_flash_types\(((?::\w+,\s*)*:\w+)\)\s*\z/, 1] }
    calls.one? ? calls.first.scan(/:(\w+)/).flatten : nil
  end

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS) do |path, source|
      next {} unless path.end_with?("/metal/flash.rb")
      types = flash_types(source)
      { flash_types: types } if types
    end
    return { unresolved: "missing matching redirect sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources:, assertion_sources: PortableParameters.sources(lock, cache, files: ASSERTION_MARKERS) }
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:observations]
    ruby = []
    rbs = []
    expected = []
    cases = {
      controller: ["ActionController::Base", [
        ['redirect_to("/records")', "::Integer", nil],
        ['redirect_to("/records", status: :see_other)', "::Integer", nil],
        ['redirect_to("/records", { status: 307 })', "::Integer", nil],
        ['redirect_to("/records")', "::String", "Ruby::MethodBodyTypeMismatch"],
        ['redirect_to(1)', "::Integer", "Ruby::ArgumentTypeMismatch"],
        ['redirect_to("/records", notice: "Saved", alert: nil, flash: { id: 1 }, allow_other_host: true)', "::Integer", nil],
        ['redirect_to("/records", { notice: "Saved", status: :see_other })', "::Integer", nil],
        ['redirect_to("/records", message: "Saved")', "::Integer", "Ruby::ArgumentTypeMismatch"],
        ['redirect_to("/records", flash: "Saved")', "::Integer", "Ruby::UnresolvedOverloading"]
      ]],
      integration: ["ActionDispatch::IntegrationTest", [
        ['assert_redirected_to("/records")', "true", nil],
        ['assert_redirected_to(/records/, status: 307)', "true", nil],
        ['assert_redirected_to("/records", { status: :ok }, "message")', "true", nil],
        ['assert_redirected_to("/records")', "::Integer", "Ruby::MethodBodyTypeMismatch"],
        ['assert_redirected_to(1)', "true", "Ruby::ArgumentTypeMismatch"]
      ]]
    }
    symbol = report[:destinations]&.first
    if symbol
      # A symbol overload makes a value that matches none of them unresolved,
      # where a string-only method reported an argument mismatch.
      cases[:controller][1].each { _1[2] = "Ruby::UnresolvedOverloading" if _1[2] == "Ruby::ArgumentTypeMismatch" }
      extra = [
        ["redirect_to(:#{symbol})", "::Integer", nil],
        ["redirect_to(:not_a_route)", "::Integer", "Ruby::UnresolvedOverloading"],
        ["redirect_to(:#{symbol}, message: \"Saved\")", "::Integer", "Ruby::UnresolvedOverloading"]
      ]
      last = report[:destinations].last
      extra.unshift(["redirect_to(:#{last})", "::Integer", nil]) if last != symbol
      if (refused = report[:refused_symbol])
        extra << ["redirect_to(:#{refused})", "::Integer", "Ruby::UnresolvedOverloading"]
      end
      cases[:controller][1].insert(1, *extra)
    end
    accepted = 0
    cases.each do |scope, (parent, calls)|
      next unless report[scope]
      header = "class SigfactoryRedirect#{scope.to_s.capitalize}Probe < ::#{parent}"
      ruby << header
      rbs << header
      calls.each_with_index do |(body, type, problem), index|
        ruby << "  def probe_#{index} = #{body}"
        rbs << "  def probe_#{index}: () -> #{type}"
        if problem
          expected << [ruby.size, problem]
        else
          accepted += 1
        end
      end
      ruby << "end"
      rbs << "end"
    end
    return { accepted:, rejected: 0 } if ruby.empty?
    diagnostics = Portable.measure({ "app/redirect_probe.rb" => ruby.join("\n") }, signature + rbs.join("\n"))[:diagnostics]
    raise "Unexpected redirect diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted:, rejected: expected.size }
  end

  # A symbol redirect calls that route's url helper with no arguments, so only a
  # named route the conformance typed with no required parts is a destination.
  # A route left untyped, or one that needs a part, is not: Rails would call
  # the helper anyway and raise, and this contract does not guess that call.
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

  # A controller that adds flash types takes more keys than the two Rails adds.
  def self.flash_types_added?(files)
    files.any? { |_, text| text.match?(/\badd_flash_types\b/) }
  end

  def self.render(lock, cache, signature, output, report, files = {})
    path = File.join(output, "redirect_observations.json")
    return [signature, { unresolved: "no redirect conformance" }] unless File.file?(path)
    observations = JSON.parse(File.read(path))
    return [signature, { unresolved: observations["unresolved"] }] if observations["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different redirect sources" unless observations.slice("lock", "sources", "assertion_sources") == expected

    symbols = observations.dig("symbols", "known") && observations.dig("symbols", "required") && observations.dig("symbols", "missing")
    raise "Symbol redirect dispatch was not checked" unless symbols
    controller = !!report[:contracts][:strong_parameters][:sources] && !flash_types_added?(files)
    integration = !!observations["assertion_sources"] && !!report[:integration][:sources]
    destinations = controller ? symbol_destinations(report[:routes]) : []
    rbs = +""
    if controller
      keywords = "?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped]"
      lines = ["(::String, #{keywords}) -> ::Integer", "(::String, redirect_options) -> ::Integer"]
      lines << "(redirect_route, #{keywords}) -> ::Integer" unless destinations.empty?
      lines << "(redirect_route, redirect_options) -> ::Integer" unless destinations.empty?
      body = +""
      body << "  type redirect_route = #{destinations.map { ":#{_1}" }.join(" | ")}\n" unless destinations.empty?
      body << "  def redirect_to: #{lines.join("\n                 | ")}\n"
      rbs << <<~RBS
        class ::ActionController::Base
          type redirect_status = ::Integer | ::Symbol
          type redirect_options = { ?status: redirect_status, ?allow_other_host: boolish, ?notice: untyped, ?alert: untyped, ?flash: ::Hash[untyped, untyped] }
        #{body.chomp}
        end
      RBS
    end
    if integration
      rbs << <<~RBS
        class ::ActionDispatch::IntegrationTest
          type redirect_match = ::String | ::Regexp
          type redirect_status = ::Integer | ::Symbol
          def assert_redirected_to: (redirect_match, ?::String?) -> true
                                  | (redirect_match, status: redirect_status) -> true
                                  | (redirect_match, { status: redirect_status }, ?::String?) -> true
        end
      RBS
    end
    assumptions = ["ordinary controller response state and Rails redirect dispatch", "only the flash types Rails adds", "standard response assertions after a request"]
    assumptions << "a symbol destination is a named route with no required parts" unless destinations.empty?
    refused = refused_symbol(report[:routes], destinations)
    [signature + rbs, { controller:, integration:, destinations:, refused_symbol: refused, observations:, assumptions: }]
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableRedirects.plan(File.binread(lock), cache))
end

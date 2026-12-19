# frozen_string_literal: true

# The contract of what a controller's redirect_to, redirect_back_or_to,
# and head give when they return. Action Pack's redirect_to ends by
# assigning the status it read
# from the options, and an assignment gives the value assigned: an
# Integer, since rack_status_code turns a symbol into its code and any
# other value into an Integer with to_i. The flash's redirect_to and the
# instrumented one give what the method they call gave, and
# redirect_back_or_to gives what its redirect_to gave. head ends with
# true. Both raise where they cannot answer, so a call that returns gives
# these. README.md beside this file says what it stands on.
#
# Boundary: this file writes no signature of its own: the gem ships the
# types. It loads no gem; controller_results_conformance.rb loads Action
# Pack.

require_relative "../../../contract"

module Contracts
  class ControllerResults < Contract
    about "A controller's redirect_to and redirect_back_or_to give the Integer status they set, and head gives true."
    after "controller_responses"

    stands_on "actionpack",
      "lib/action_controller/metal/redirecting.rb" => [
        "ActionController::Redirecting#redirect_to: raise AbstractController::DoubleRenderError if response_body",
        "ActionController::Redirecting#redirect_to: proposed_status = _extract_redirect_to_status(options, response_options)",
        "ActionController::Redirecting#redirect_to: self.status        = proposed_status",
        "ActionController::Redirecting#_extract_redirect_to_status: ActionDispatch::Response.rack_status_code(options.delete(:status))",
        "ActionController::Redirecting#_extract_redirect_to_status: ActionDispatch::Response.rack_status_code(response_options[:status])",
        "ActionController::Redirecting#_extract_redirect_to_status: 302",
        "ActionController::Redirecting#redirect_back_or_to: redirect_to request.referer, allow_other_host: allow_other_host, **options",
        "ActionController::Redirecting#redirect_back_or_to: redirect_to fallback_location, **options"
      ],
      "lib/action_controller/metal/flash.rb" => [
        "ActionController::Flash#redirect_to: super(options, response_options_and_flash)"
      ],
      "lib/action_controller/metal/instrumentation.rb" => [
        "ActionController::Instrumentation#redirect_to: result = super",
        "ActionController::Instrumentation#redirect_to: result"
      ],
      "lib/action_controller/metal/head.rb" => [
        "ActionController::Head#head: true"
      ]
    stands_on "rack", "lib/rack/utils.rb" => ["Rack::Utils#status_code: SYMBOL_TO_STATUS_CODE.fetch(status) do", "Rack::Utils#status_code: status.to_i"]
    at_run_time "Rack::Utils::SYMBOL_TO_STATUS_CODE", free: "a symbol it does not hold raises, so a returning call gives an Integer either way"
    observed_by "controller_results_conformance"
    assumes "no module of the app or a gem defines redirect_to, head, or _extract_redirect_to_status ahead of Action Pack's in a controller; the gem withholds the type where the booted app shows one"

    REDIRECT = ["ActionController::Redirecting#redirect_to", "ActionController::Redirecting#_extract_redirect_to_status"].freeze
    gives "ActionController::Instrumentation#redirect_to", "(*untyped) -> ::Integer",
      by: ["ActionController::Instrumentation#redirect_to", "ActionController::Flash#redirect_to", *REDIRECT],
      # The status is what _extract_redirect_to_status gives, a private
      # method a controller can override, as one that returns the String
      # "302" does: the signatures do not show a private override.
      calls: ["ActionController::Redirecting#_extract_redirect_to_status"]
    # redirect_back_or_to ends with a redirect_to on self in both branches,
    # which reaches the instrumented one first.
    gives "ActionController::Redirecting#redirect_back_or_to", "(untyped fallback_location, ?allow_other_host: untyped, **untyped) -> ::Integer",
      by: ["ActionController::Redirecting#redirect_back_or_to", "ActionController::Instrumentation#redirect_to", "ActionController::Flash#redirect_to", *REDIRECT],
      calls: ["ActionController::Instrumentation#redirect_to", "ActionController::Redirecting#_extract_redirect_to_status"]
    gives "ActionController::Head#head", "(untyped status, ?untyped options) -> true", by: ["ActionController::Head#head"]

    # What the conformance must see: the result of each call on a
    # controller of its own, and the status the response got.
    SEEN = {
      "redirect" => [302, 302], "redirect_status" => [303, 303], "redirect_code" => [301, 301],
      "redirect_flash" => [302, 302], "back" => [302, 302], "back_fallback" => [303, 303],
      "head" => [true, 204], "head_symbol" => [true, 200]
    }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
    end

    # Lean holds what the conformance saw to the model: each redirect gave
    # the Integer status it set, each head gave true, and the redirect
    # with no status gave the model's default. The rows are the keys of
    # SEEN, so a row the conformance did not hand over stops here. A
    # value that is neither an Integer nor true is written as another
    # value, so Lean refuses it rather than Ruby.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      value = lambda do |given|
        case given
        when true then ".true_"
        when Integer then "(.integer (#{given}))"
        else "(.other 0)"
        end
      end
      heads, redirects = SEEN.keys.partition { _1.start_with?("head") }
      rows = redirects.map { |name| seen.fetch(name).then { |given, status| lean.tuple(value.(given), "(#{Integer(status)})") } }
      lean.decide "agrees", lean.list(rows), lean.list(heads.map { value.(seen.fetch(_1).first) }), value.(seen.fetch("redirect").first),
        about: "Each redirect gave the Integer status it set, each head gave true, and a redirect with no status gave 302."
    end

    def self.examples(probe, _report)
      rbs = "class Desk\n  include ActionController::Instrumentation\n  include ActionController::Head\nend\n" \
            "module ActionController\n  module Instrumentation\n    def redirect_to: (*untyped) -> ::Integer\n  end\n" \
            "  module Head\n    def head: (untyped status, ?untyped options) -> true\n  end\nend\n"
      probe.with(ruby: "", rbs:)
      probe.accepts "desk.redirect_to(\"/parcels\")", desk: "::Desk", as: "::Integer"
      probe.accepts "desk.redirect_to(\"/parcels\", status: :see_other)", desk: "::Desk", as: "::Integer"
      probe.accepts "desk.head(:ok)", desk: "::Desk", as: "true"
      probe.refuses "desk.redirect_to(\"/parcels\").upcase", desk: "::Desk", because: "Ruby::NoMethod"
    end
  end
end

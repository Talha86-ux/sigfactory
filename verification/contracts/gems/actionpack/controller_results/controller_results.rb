# frozen_string_literal: true

# The contract of what a controller's redirect_to and head give when they
# return. Action Pack's redirect_to ends by assigning the status it read
# from the options, and an assignment gives the value assigned: an
# Integer, since rack_status_code turns a symbol into its code and any
# other value into an Integer with to_i. The flash's redirect_to and the
# instrumented one give what the method they call gave. head ends with
# true. Both raise where they cannot answer, so a call that returns gives
# these. README.md beside this file says what it stands on.
#
# Boundary: this file writes no signature of its own: the gem ships the
# types. It loads no gem; controller_results_conformance.rb loads Action
# Pack.

require_relative "../../../contract"

module Contracts
  class ControllerResults < Contract
    about "A controller's redirect_to gives the Integer status it set, and head gives true."
    after "controller_responses"

    stands_on "actionpack",
      "lib/action_controller/metal/redirecting.rb" => [
        "ActionController::Redirecting#redirect_to: raise AbstractController::DoubleRenderError if response_body",
        "ActionController::Redirecting#redirect_to: proposed_status = _extract_redirect_to_status(options, response_options)",
        "ActionController::Redirecting#redirect_to: self.status        = proposed_status",
        "ActionController::Redirecting#_extract_redirect_to_status: ActionDispatch::Response.rack_status_code(options.delete(:status))",
        "ActionController::Redirecting#_extract_redirect_to_status: ActionDispatch::Response.rack_status_code(response_options[:status])",
        "ActionController::Redirecting#_extract_redirect_to_status: 302"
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
    assumes "no module of the app or a gem defines redirect_to or head ahead of Action Pack's in a controller; the gem withholds the type where the booted app shows one"

    REDIRECT = ["ActionController::Redirecting#redirect_to", "ActionController::Redirecting#_extract_redirect_to_status"].freeze
    gives "ActionController::Instrumentation#redirect_to", "(*untyped) -> ::Integer",
      by: ["ActionController::Instrumentation#redirect_to", "ActionController::Flash#redirect_to", *REDIRECT]
    gives "ActionController::Head#head", "(untyped status, ?untyped options) -> true", by: ["ActionController::Head#head"]

    # What the conformance must see: the result of each call on a
    # controller of its own, and the status the response got.
    SEEN = {
      "redirect" => [302, 302], "redirect_status" => [303, 303], "redirect_code" => [301, 301],
      "redirect_flash" => [302, 302], "head" => [true, 204], "head_symbol" => [true, 200]
    }.freeze

    def self.write(page)
      page.observed(**SEEN.transform_keys(&:to_sym))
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

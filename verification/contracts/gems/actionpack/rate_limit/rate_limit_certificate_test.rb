# frozen_string_literal: true

# Holds the certificate of the rate_limit contract to what it is for: Lean
# accepts the keys and outcomes the conformance measured, and refuses a
# wrong key, a wrong outcome, a limited request that did not raise, and a
# signature whose lambda self is the class. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "rate_limit"

class RateLimitCertificateTest < Minitest::Test
  include Contracts::ContractCase

  KEYS = Contracts::RateLimit::KEYS
  LIMITS = Contracts::RateLimit::LIMITS
  OWNER = "SessionsController"

  def signatures(owner = OWNER, self_type: "::#{owner}")
    lines = %i[callback symbol].product(%i[callback symbol]).map do |by, with|
      callback = "^() [self: #{self_type}] -> untyped"
      by_type = by == :callback ? callback : "Symbol"
      with_type = with == :callback ? callback : "Symbol"
      "(to: untyped, within: untyped, ?by: #{by_type}, ?with: #{with_type}, ?store: untyped, ?name: untyped, ?scope: untyped, **untyped options) -> untyped"
    end
    <<~RBS
      class ::ActionController::ActionControllerError < ::StandardError
      end
      class ::ActionController::TooManyRequests < ::ActionController::ActionControllerError
      end
      class ::#{owner}
        def self.rate_limit: #{lines.join("\n                    | ")}
      end
    RBS
  end

  def accepted(keys: KEYS, limits: LIMITS, too_many: true, by_self: true, with_self: true, owners: [OWNER], text: nil)
    text ||= signatures
    report = { owners:, observations: { keys:, limits:, too_many:, by_self:, with_self: } }
    certified("rate_limit", report:, signatures: text)
  end

  def test_what_rails_gives_is_accepted_and_each_change_is_refused
    assert_certificate(
      "a cache key with the wrong scope" => {
        keys: KEYS.map { _1.merge("key" => _1["key"].sub("sessions", "users")) }
      },
      "a count above the limit that stayed allowed" => {
        limits: LIMITS.map { _1["count"] == 3 ? _1.merge("limited" => false) : _1 }
      },
      "a limited request that did not raise" => { too_many: false },
      "a by: lambda that did not run on the controller" => { by_self: false },
      "a signature whose lambda self is the class" => {
        text: signatures(self_type: "singleton(::#{OWNER})")
      }
    ) { |**change| accepted(**change) }
  end
end

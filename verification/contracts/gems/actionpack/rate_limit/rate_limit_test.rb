# frozen_string_literal: true

# The contract names TooManyRequests when the conformance saw the rate
# limit behaviour, and writes nothing when no conformance ran. Controllers
# that already hold rate_limit overloads are the ones it certifies.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "rate_limit"

class RateLimitTest < Minitest::Test
  include Contracts::ContractCase

  PATH = "app/controllers/sessions_controller.rb"
  SOURCE = <<~RUBY
    class SessionsController < ActionController::Base
      def label = "ok"
    end
  RUBY
  OVERLOADS = Contracts::RateLimit.overloads("SessionsController").freeze
  BEFORE = <<~RBS
    module ::ActionController
    end
    class ::ActionController::Base
    end
    class ::ActionController::ActionControllerError < ::StandardError
    end
    class ::SessionsController < ::ActionController::Base
      def label: () -> ::String
      def self.rate_limit: #{OVERLOADS.join("\n                    | ")}
    end
  RBS

  def shop(text: BEFORE, files: { PATH => SOURCE }, seen: Contracts::RateLimit::SEEN)
    controllers = Controllers.of(files)
    report = { contracts: { strong_parameters: { written: true, controllers: } } }
    written("rate_limit", text:, files:, sources: {}, report:, seen:)
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }],
      written("rate_limit", text: BEFORE, files: { PATH => SOURCE },
        report: { contracts: { strong_parameters: { written: true, controllers: Controllers.of(PATH => SOURCE) } } })
  end

  def test_too_many_requests_is_named_when_the_behaviour_holds
    text, report = shop
    assert report[:written]
    assert_equal ["SessionsController"], report.fetch(:owners)
    assert_includes text, "class ::ActionController::TooManyRequests < ::ActionController::ActionControllerError"
    # Probe is not run here: Chain.measure would write rate_limit again on
    # top of the overloads this test plants to stand in for the pipeline.
  end

  def test_a_controller_without_rate_limit_is_not_certified
    text = BEFORE.sub(/def self\.rate_limit:.*\n(?:\s+\| .*\n)*/, "")
    written, report = shop(text:)
    assert report[:written]
    assert_equal [], report.fetch(:owners)
    assert_includes written, "TooManyRequests"
  end
end

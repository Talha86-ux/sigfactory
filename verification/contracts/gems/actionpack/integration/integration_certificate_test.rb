# frozen_string_literal: true

# Holds the certificate of the integration contract to what it is for: Lean
# accepts each written overload whose return the model admits, and refuses
# a request that returns another type, a selection that never returns nil,
# and a response assertion that may return nil. Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integration"

class IntegrationCertificateTest < Minitest::Test
  include Contracts::ContractCase

  NODES = "::Nokogiri::XML::NodeSet"

  def signatures(request: "::Integer", response: "true", selection: "#{NODES}?")
    <<~RBS
      class ::ActionDispatch::IntegrationTest
        def get: (::String, ?params: untyped) -> #{request}
        def post: (::String, ?params: untyped) -> ::Integer
        def assert_response: (::Integer | ::Symbol, ?::String?) -> #{response}
        def assert_select: (::String, ?untyped, ?::String?) -> #{selection}
                         | (::String, ?count: ::Integer, **untyped) -> #{NODES}?
      end
    RBS
  end

  def refused(**returns)
    taken, printed = certified("integration", report: {}, signatures: signatures(**returns))
    refute taken
    assert_includes printed, "is false"
  end

  def test_the_returns_the_model_admits_are_accepted
    assert_equal [true, ""], certified("integration", report: {}, signatures: signatures)
  end

  def test_a_request_that_returns_another_type_is_refused
    refused(request: "true")
  end

  def test_a_selection_that_never_returns_nil_is_refused
    refused(selection: NODES)
  end

  def test_a_response_assertion_that_may_return_nil_is_refused
    refused(response: "true?")
  end
end

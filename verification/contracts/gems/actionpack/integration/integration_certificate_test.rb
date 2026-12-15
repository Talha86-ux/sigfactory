# frozen_string_literal: true

# Holds the certificate of the integration contract to what it is for: Lean
# accepts each written overload whose return the model admits, and refuses
# a request that returns another type, a selection that never returns nil,
# and a response assertion that may return nil. It holds each route
# helper the test answers to the shapes the routes model gives its route,
# and refuses one with an overload taken away or a required key more.
# Each case runs `certify`
# and Lean on a made-up output folder, so it needs `lean` and no
# application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integration"

class IntegrationCertificateTest < Minitest::Test
  include Contracts::ContractCase

  NODES = "::Nokogiri::XML::NodeSet"
  ID = "(::String | ::Integer | ::ActionDispatch::Routing::_PathParameter)"
  FORMAT = "(::String | ::Symbol)?"
  # The overloads the routes contract writes for a show route with a
  # query key, as the integration contract gives them to the test.
  PARCEL = [
    "(#{ID}, ?#{FORMAT}, ?anchor: ::String?, ?q: ::String) -> ::String",
    "(#{ID}, format: #{FORMAT}, ?anchor: ::String?, ?q: ::String) -> ::String",
    "(id: #{ID}, ?format: #{FORMAT}, ?anchor: ::String?, ?q: ::String) -> ::String"
  ].freeze
  REPORT = { route_helpers: [{ name: "parcel_path", required: ["id"], format_segment: true, query_keys: ["q"] }] }.freeze

  def signatures(request: "::Integer", response: "true", selection: "#{NODES}?", parcel: PARCEL)
    <<~RBS
      class ::ActionDispatch::IntegrationTest
        def get: (::String, ?params: untyped) -> #{request}
        def post: (::String, ?params: untyped) -> ::Integer
        def assert_response: (::Integer | ::Symbol, ?::String?) -> #{response}
        def assert_select: (::String, ?untyped, ?::String?) -> #{selection}
                         | (::String, ?count: ::Integer, **untyped) -> #{NODES}?
        def parcel_path: #{parcel.join("\n                       | ")}
      end
    RBS
  end

  def accepted(report: REPORT, **returns) = certified("integration", report:, signatures: signatures(**returns))

  def test_the_returns_the_model_admits_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a request that returns another type" => { request: "true" },
      "a selection that never returns nil" => { selection: NODES },
      "a response assertion that may return nil" => { response: "true?" },
      "a route helper with an overload taken away" => { parcel: PARCEL.first(2) },
      "a route helper with a required key more" =>
        { report: { route_helpers: [REPORT.fetch(:route_helpers).first.merge(required: %w[id slug])] } }
    ) { |**change| accepted(**change) }
  end


  # As many route helpers as MANY, as an application of many resources has.
  NAMES = (1..MANY).map { "shelf#{_1}_path" }.freeze

  def wide(parcel: PARCEL)
    helpers = NAMES.map { |name| "  def #{name}: #{(name == NAMES.last ? parcel : PARCEL).join("\n    | ")}\n" }.join
    report = { route_helpers: NAMES.map { REPORT.fetch(:route_helpers).first.merge(name: _1) } }
    certified("integration", report:, signatures: signatures.sub("end\n", "#{helpers}end\n"))
  end

  def test_many_route_helpers_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a route helper among many with an overload taken away" => { parcel: PARCEL.first(2) }
    ) { |**change| wide(**change) }
  end
end

# frozen_string_literal: true

# Holds the certificate of the route parameters contract to what it is
# for: Lean accepts the written keys where every read under the class's
# params holds, and refuses a key that a route does not give, a read that
# something on its way writes, and a key the RBS alone adds. Each case
# runs `certify` and Lean on a made-up output folder, so it needs `lean`
# and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "route_parameters"

class RouteParametersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  SIGNATURES = <<~RBS
    module ::ActionController
      type parameter_value = untyped
      class Parameters
      end
    end
    interface ::_ParcelsControllerRouteParameters
      def []: (:id | "id") -> ::String
            | (::String | ::Symbol) -> ::ActionController::parameter_value
    end
    class ::ParcelsController
      def params: () -> (::ActionController::Parameters & ::_ParcelsControllerRouteParameters)
    end
  RBS

  def read(key, routes, cleared: true, holder: "ParcelsController")
    { owner: "ParcelsController", holder:, method: "show", key:, line: 3, reason: nil, cleared:, routes: }
  end

  def accepted(reads: [read("id", [["id"], %w[id part]]), read("page", [[]])], signatures: SIGNATURES)
    certified("route_parameters", report: { typed: { ParcelsController: ["id"] }, reads: }, signatures:)
  end

  def test_keys_that_every_route_gives_are_accepted_and_each_change_is_refused
    assert_certificate(
      "a route with no segment for a typed key" => { reads: [read("id", [["id"], []])] },
      "a read that something on its way writes" => { reads: [read("id", [["id"]], cleared: false)] },
      "a key the rbs alone adds" =>
        { signatures: SIGNATURES.sub(%(def []: (:id | "id") -> ::String\n), %(def []: (:id | "id") -> ::String\n        | (:page | "page") -> ::String\n)) }
    ) { |**change| accepted(**change) }
  end


  # A key that as many routes as MANY reach, among as many reads.
  ROUTES = (1..MANY).map { ["id", "part_#{_1}"] }.freeze
  def reads = [read("id", ROUTES), *(1..MANY).map { read("key_#{_1}", [[]]) }]

  def test_a_key_of_many_routes_among_many_reads_is_accepted_and_each_change_is_refused
    assert_certificate(
      "one route among many with no segment for the key" => { reads: [read("id", ROUTES[0..-2] + [["part_60"]]), *reads.drop(1)] }
    ) { |reads: self.reads| accepted(reads:) }
  end
end

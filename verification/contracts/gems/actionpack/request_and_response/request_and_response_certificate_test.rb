# frozen_string_literal: true

# Lean holds what the conformance saw of a controller's request and
# response to the model, which replays the same requests, and the class
# of each reader to the class the written signature names. Each change
# below takes one answer away, and Lean refuses it.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "request_and_response"

class RequestAndResponseCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::RequestAndResponse
  SIGNATURES = CONTRACT::SIGNATURES +
    "class ::ActionController::Base\n  def request: () -> ::ActionDispatch::Request\n  def response: () -> ::ActionDispatch::Response\nend\n"

  def report(**changed)
    { "observations" => CONTRACT::SEEN.merge(changed.transform_keys(&:to_s)) }
  end

  def certify(signatures = SIGNATURES, **changed) = certified("request_and_response", report: report(**changed), signatures:)

  def test_lean_holds_the_answers_to_the_model_and_each_change_is_refused
    classes = CONTRACT::SEEN["classes"]
    assert_certificate(
      "an xhr? that answers true with no header" => { xhr: [true, true] },
      "a fullpath without its query" => { paths: ["/parcels", "/parcels"] },
      "a request header read back at another key" => { headers: ["stamped", nil, ["x-parcel"]] },
      "a response header kept in its written case" => { headers: ["stamped", "stamped", ["X-Parcel"]] },
      "an env of another class" => { classes: [*classes[0, 2], "Rack::Headers", *classes[3..]] }
    ) { |**changed| certify(**changed) }
  end

  def test_a_written_reader_of_another_class_is_refused
    taken, printed = certify(SIGNATURES.sub("-> ::Rack::Headers", "-> ::Hash[::String, untyped]"))
    refute taken
    assert_match Contracts::ContractCase::REFUSED, printed
  end
end

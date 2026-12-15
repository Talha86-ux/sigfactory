# frozen_string_literal: true

# What the request and response contract writes on a made-up run, that the
# checker holds the uses its examples name against that text, and that it
# writes nothing with no controller ancestry, when no conformance ran, or
# when the conformance saw another answer. The shop has no controller, so
# its run never reaches the signatures.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "request_and_response"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class RequestAndResponseTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\nmodule ::ActionController\nend\nclass ::ActionController::Base\nend\n"
  ANCESTRY = { contracts: { strong_parameters: { written: true } } }.freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/rack/request.rb" => { gem: "rack-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::RequestAndResponse::SEEN.transform_keys(&:to_sym)

  def test_a_controller_gets_the_request_and_the_response
    text, report = written("request_and_response", text: BEFORE, report: ANCESTRY, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "class ::ActionController::Base\n  def request: () -> ::ActionDispatch::Request\n" \
      "  def response: () -> ::ActionDispatch::Response\nend\n"
    assert_includes text, "    def env: () -> ::Hash[::String, untyped]\n"
    assert_includes text, "    def headers: () -> ::Rack::Headers\n"
    assert_equal Contracts::RequestAndResponse.assumptions, report[:assumptions]
  end

  def test_a_request_reader_that_cookies_wrote_is_not_written_again
    cookies = "#{BEFORE}class ::ActionController::Base\n  def request: () -> ::ActionDispatch::Request\nend\n"
    text, = written("request_and_response", text: cookies, report: ANCESTRY, sources: SOURCES, seen: SEEN)
    assert_equal 1, text.scan("def request:").size
    assert_includes text, "class ::ActionController::Base\n  def response: () -> ::ActionDispatch::Response\nend\n"
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("request_and_response", text: BEFORE, report: ANCESTRY, sources: SOURCES, seen: SEEN)
    assert_equal 4, Contracts::RequestAndResponse.probe(text, report)
  end

  def test_no_controller_ancestry_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no verified controller ancestry" }],
      written("request_and_response", text: BEFORE, report: { contracts: {} })
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("request_and_response", text: BEFORE, report: ANCESTRY)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(xhr: [true, true])
    assert_raises(RuntimeError) { written("request_and_response", text: BEFORE, report: ANCESTRY, sources: SOURCES, seen:) }
  end
end

# frozen_string_literal: true

# What the flash and session contract writes on a made-up run, that the
# checker holds the uses its examples name against that text, and that it
# writes nothing with no controller ancestry, when no conformance ran, or
# when the conformance saw another answer. The shop has no controller, so
# its run never reaches the signatures.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "flash_and_session"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class FlashAndSessionTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\nmodule ::ActionController\nend\nclass ::ActionController::Base\nend\n"
  ANCESTRY = { contracts: { strong_parameters: { written: true } } }.freeze
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { "lib/rack/session/abstract/id.rb" => { gem: "rack-session-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::FlashAndSession::SEEN.transform_keys(&:to_sym)

  def test_a_controller_gets_the_flash_and_the_session_of_its_request
    text, report = written("flash_and_session", text: BEFORE, report: ANCESTRY, sources: SOURCES, seen: SEEN)
    assert report[:written]
    assert_includes text, "class ::ActionController::Base\n  def flash: () -> ::ActionDispatch::Flash::FlashHash\n" \
      "  def session: () -> (::ActionDispatch::Request::Session | ::Rack::Session::Abstract::SessionHash)\nend\n"
    assert_includes text, "    class Session\n      def []: (session_key) -> untyped\n"
    assert_includes text, "      class SessionHash\n        type session_key = ::ActionDispatch::Request::session_key\n        def []: (session_key) -> untyped\n"
    assert_includes text, "      def keys: () -> ::Array[::String]\n"
    assert_includes text, "      def now: () -> ::ActionDispatch::Flash::FlashNow\n"
    refute_includes text, "class ::ActionController::API"
    assert_equal Contracts::FlashAndSession.assumptions, report[:assumptions]
  end

  def test_an_api_controller_gets_the_session_and_no_flash
    text, = written("flash_and_session", text: "#{BEFORE}class ::ActionController::API\nend\n", report: ANCESTRY, sources: SOURCES, seen: SEEN)
    assert_includes text, "class ::ActionController::API\n  def session: () -> (::ActionDispatch::Request::Session | ::Rack::Session::Abstract::SessionHash)\nend\n"
    refute_match(/class ::ActionController::API\n  def flash/, text)
  end

  def test_the_checker_holds_the_uses_of_the_examples
    text, report = written("flash_and_session", text: BEFORE, report: ANCESTRY, sources: SOURCES, seen: SEEN)
    assert_equal 4, Contracts::FlashAndSession.probe(text, report)
  end

  def test_no_controller_ancestry_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no verified controller ancestry" }],
      written("flash_and_session", text: BEFORE, report: { contracts: {} })
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("flash_and_session", text: BEFORE, report: ANCESTRY)
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(flash: SEEN[:flash].dup.tap { _1[0] = "Hash" })
    assert_raises(RuntimeError) { written("flash_and_session", text: BEFORE, report: ANCESTRY, sources: SOURCES, seen:) }
  end
end

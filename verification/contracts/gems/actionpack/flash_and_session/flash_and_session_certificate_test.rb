# frozen_string_literal: true

# Lean holds what the conformance saw of the session classes and the
# flash to the model, which replays the same calls and proves every key a
# String. Each change below takes one answer away, and Lean refuses it.
# The writer stops where the written keys are not Array[String].

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "flash_and_session"

class FlashAndSessionCertificateTest < Minitest::Test
  include Contracts::ContractCase

  CONTRACT = Contracts::FlashAndSession
  SIGNATURES = CONTRACT::SESSION + CONTRACT::FLASH

  def report(session: {}, flash: {})
    sessions = CONTRACT::SESSIONS.map(&:dup)
    session.each { |at, given| sessions[0][at] = given }
    flashes = CONTRACT::FLASHES.dup
    flash.each { |at, given| flashes[at] = given }
    { "observations" => { "sessions" => sessions, "flash" => flashes } }
  end

  def test_lean_holds_the_answers_to_the_model_and_each_change_is_refused
    assert_certificate(
      "a read by the String that misses" => { session: { 1 => [1, nil] } },
      "a key that the write did not make" => { session: { 2 => %w[count extra] } },
      "a key still held after delete" => { session: { 3 => [true, true] } },
      "a fetch with a block that gives the default" => { session: { 5 => %w[none none] } },
      "flash keys in another order" => { flash: { 3 => %w[alert notice] } },
      "a keep of a key that gives the flash" => { flash: { 5 => %w[flash flash flash] } },
      "no session class seen" => [{ "observations" => { "sessions" => [], "flash" => CONTRACT::FLASHES } }]
    ) do |*args, **changed|
      certified("flash_and_session", report: args.first || report(**changed), signatures: SIGNATURES)
    end
  end

  def test_written_keys_of_another_type_stop_the_writer
    changed = SIGNATURES.sub("def keys: () -> ::Array[::String]", "def keys: () -> ::Array[::Symbol]")
    assert_raises(RuntimeError) { certified("flash_and_session", report: report, signatures: changed) }
  end
end

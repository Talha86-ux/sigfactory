# frozen_string_literal: true

# The pipeline checks the evidence. The gem writes the forwarded names.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integration_readers"
require_relative "../../../../pipeline/chain"

class IntegrationReadersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/action_dispatch/testing/integration.rb" => { gem: "actionpack-0.0.0", sha256: "0" * 64 } }.freeze

  def test_the_readers_and_public_methods
    text, report = written("integration_readers", text: BEFORE, sources: SOURCES, seen: { answers: %w[request response session flash process] })
    assert_equal BEFORE, text
    assert_equal %w[request response session flash process], report[:answers]
    assert_equal 5, Contracts::IntegrationReaders.probe(text, report.merge(written: true))
  end

  def test_a_missing_reader_stops_the_contract
    assert_raises(RuntimeError) do
      written("integration_readers", text: BEFORE, sources: SOURCES, seen: { answers: ["request"] })
    end
  end
end

# frozen_string_literal: true

# The pipeline checks the evidence. The gem writes the two names.
require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "integration_readers"
require_relative "../../../../pipeline/chain"

class IntegrationReadersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/action_dispatch/testing/integration.rb" => { gem: "actionpack-0.0.0", sha256: "0" * 64 } }.freeze

  def test_both_readers_and_no_other_name
    text, report = written("integration_readers", text: BEFORE, sources: SOURCES, seen: { answers: %w[request response] })
    assert_equal BEFORE, text
    assert_equal %w[request response], report[:answers]
    assert_equal 2, Contracts::IntegrationReaders.probe(text, report.merge(written: true))
  end

  def test_a_missing_reader_stops_the_contract
    assert_raises(RuntimeError) do
      written("integration_readers", text: BEFORE, sources: SOURCES, seen: { answers: ["request"] })
    end
  end
end

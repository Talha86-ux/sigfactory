# frozen_string_literal: true

# What the delegations contract does on a made-up run: it writes no
# signature, and it stops the run when the conformance saw another
# answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "delegations"

class DelegationsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/active_support/delegation.rb" => { gem: "activesupport-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::Delegations::SEEN.transform_keys(&:to_sym)

  def test_it_forwards_delegate_and_writes_no_signature
    text, = written("delegations", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ method: "Module#delegate", by: Contracts::Delegations::BY }], Contracts::Delegations.forwards
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { same: SEEN[:same].merge("a prefix" => false) }
    assert_raises(RuntimeError) { written("delegations", text: BEFORE, sources: SOURCES, seen:) }
  end
end

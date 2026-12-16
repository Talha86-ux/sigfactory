# frozen_string_literal: true

# What the current_attributes contract does on a made-up run: it writes
# no signature, and it stops the run when the conformance saw another
# answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "current_attributes"

class CurrentAttributesTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/active_support/current_attributes.rb" => { gem: "activesupport-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::CurrentAttributes::SEEN.transform_keys(&:to_sym)

  def test_it_forwards_method_added_and_writes_no_signature
    text, = written("current_attributes", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ method: "ActiveSupport::CurrentAttributes::<<self#method_added", by: Contracts::CurrentAttributes::BY }],
      Contracts::CurrentAttributes.forwards
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = { same: SEEN[:same].merge("a subclass has its own instance" => false) }
    assert_raises(RuntimeError) { written("current_attributes", text: BEFORE, sources: SOURCES, seen:) }
  end
end

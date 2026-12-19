# frozen_string_literal: true

# What the memoized helpers contract does on a made-up run: it writes no
# signature, and it stops the run when the conformance saw another
# answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "memoized_helpers"

class MemoizedHelpersTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::ParcelsController\nend\n"
  SOURCES = { "lib/rspec/core/memoized_helpers.rb" => { gem: "rspec-core-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::MemoizedHelpers::SEEN.transform_keys(&:to_sym)

  def test_it_forwards_let_and_writes_no_signature
    text, = written("memoized_helpers", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ method: "RSpec::Core::MemoizedHelpers::ClassMethods#let", by: Contracts::MemoizedHelpers::BY }], Contracts::MemoizedHelpers.forwards
  end

  def test_another_answer_of_the_gem_stops_the_run
    seen = { same: SEEN[:same].merge("a later let of the same name" => false) }
    assert_raises(RuntimeError) { written("memoized_helpers", text: BEFORE, sources: SOURCES, seen:) }
  end
end

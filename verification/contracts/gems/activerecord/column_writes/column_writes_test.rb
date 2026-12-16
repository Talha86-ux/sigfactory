# frozen_string_literal: true

# What the column writes contract does on a made-up run: it writes no
# signature, it names what the gem reads through, and it stops the run
# when the conformance saw another answer.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "column_writes"

class ColumnWritesTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/active_record/attribute_methods/write.rb" => { gem: "activerecord-0.0.0", sha256: "f" * 64 } }.freeze
  SEEN = Contracts::ColumnWrites::SEEN.transform_keys(&:to_sym)

  def test_it_writes_through_write_attribute_and_writes_no_signature
    text, = written("column_writes", text: BEFORE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE, text
    assert_equal [{ method: Contracts::ColumnWrites::WRITE, by: Contracts::ColumnWrites::BY }], Contracts::ColumnWrites.writes
  end

  # The gem names the same method when it asks whether the contract
  # stands, so the two names are one.
  def test_the_method_is_the_one_the_gem_asks_about
    require_relative "../../../../../lib/sigfactory/signatures"
    assert_equal Sigfactory::Signatures::COLUMN_WRITE, Contracts::ColumnWrites::WRITE
  end

  def test_another_answer_of_the_gems_stops_the_run
    seen = SEEN.merge(kept_target: false)
    assert_raises(RuntimeError) { written("column_writes", text: BEFORE, sources: SOURCES, seen:) }
  end
end

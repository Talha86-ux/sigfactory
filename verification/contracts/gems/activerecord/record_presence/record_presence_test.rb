# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "record_presence"

class RecordPresenceTest < Minitest::Test
  include Contracts::ContractCase

  FILE = Contracts::RecordPresence::FILE
  SOURCES = { FILE => { gem: "activerecord-0.0.0", sha256: "f" * 64 } }.freeze
  BEFORE = "class ::Parcel\nend\n"

  def test_observed_core_methods
    text, report = written("record_presence", text: BEFORE, sources: SOURCES, seen: { gave: [true, false], files: [FILE, FILE] })
    assert report[:written]
    assert_includes text, "module ::ActiveRecord::Core\n  def present?: () -> true\n  def blank?: () -> false\nend\n"
  end

  def test_no_evidence
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("record_presence", text: BEFORE)
  end

  def test_replacement
    [[false, false, FILE], [true, true, FILE], [true, false, "other.rb"]].each do |present, blank, source|
      assert_raises(RuntimeError) do
        written("record_presence", text: BEFORE, sources: SOURCES, seen: { gave: [present, blank], files: [source, FILE] })
      end
    end
  end
end

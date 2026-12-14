# frozen_string_literal: true

# What the Turbo contract writes on a made-up run, and that it writes
# nothing where the cable assertions did not write, where another engine
# file is locked, or when no conformance ran. No shop run locks Turbo, so
# WRITTEN holds the text the contract wrote, from an area directory,
# before it moved here.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "turbo_test_helper"

class TurboTestHelperTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  CABLE = { contracts: { cable_assertions: { written: true } } }.freeze
  ENGINE = "lib/turbo/engine.rb"
  # Made-up evidence, for a run with no lock and no archives.
  SOURCES = { ENGINE => { gem: "turbo-rails-0.0.0", sha256: Contracts::TurboTestHelper::ENGINE_SHA256 } }.freeze
  SEEN = { cases: Contracts::CableAssertions::CASES }.freeze

  WRITTEN = <<~RBS
    class ::ActiveSupport::TestCase
      include ::ActionCable::TestHelper
    end
  RBS

  def test_what_it_writes_is_the_text_it_wrote_before_it_moved
    text, report = written("turbo_test_helper", text: BEFORE, report: CABLE, sources: SOURCES, seen: SEEN)
    assert_equal BEFORE + WRITTEN, text
    assert report[:written]
  end

  def test_no_cable_assertions_leave_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "the cable assertions were not written" }],
      written("turbo_test_helper", text: BEFORE, report: { contracts: {} }, sources: SOURCES, seen: SEEN)
  end

  def test_another_engine_file_leaves_the_signatures_as_they_are
    other = { ENGINE => SOURCES.fetch(ENGINE).merge(sha256: "f" * 64) }
    assert_equal [BEFORE, { unresolved: "another Turbo engine file than the one that was read" }],
      written("turbo_test_helper", text: BEFORE, report: CABLE, sources: other, seen: SEEN)
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "the cable assertions were not written" }], written("turbo_test_helper", text: BEFORE)
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("turbo_test_helper", text: BEFORE, report: CABLE, sources: SOURCES)
  end
end

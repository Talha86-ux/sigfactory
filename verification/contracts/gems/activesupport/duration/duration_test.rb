# frozen_string_literal: true

# The contract writes nothing when no conformance ran and when its
# conformance found other files loaded than the ones it stands on.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "duration"

class DurationTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("duration", text: BEFORE)
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/active_support/duration.rb of activesupport-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("duration", text: BEFORE, observations: { unresolved: reason })
  end

  NUMERIC = "lib/active_support/core_ext/numeric/time.rb"
  INTEGER = "lib/active_support/core_ext/integer/time.rb"

  def duration_text(numeric, integer)
    sources = { NUMERIC => { aliases: numeric }, INTEGER => { aliases: integer } }
    text, = written("duration", text: BEFORE, sources:, seen: Contracts::Duration::SEEN)
    text
  end

  def test_the_calendar_names_follow_the_aliases_of_the_locked_bodies
    text = duration_text([%w[week weeks]], [%w[month months], %w[year years]])
    %w[week month months year years].each { assert_includes text, "  def #{_1}: () -> ::ActiveSupport::Duration\n" }
    text = duration_text([], [%w[month years]])
    refute_includes text, "def week:"
    refute_includes text, "def month:"
    assert_includes text, "  def months: () -> ::ActiveSupport::Duration\n"
  end

  def test_a_number_compares_with_a_duration
    text = duration_text([], [])
    %w[::Float ::Integer].each do |owner|
      assert_includes text, "class #{owner}\n  def <: (::ActiveSupport::Duration) -> bool\n      | ...\n"
    end
  end
end

# frozen_string_literal: true

# The contract writes nothing when no conformance ran and when its
# conformance found other files loaded than the ones it stands on.

require "minitest/autorun"
require_relative "../../../contract_case"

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
end

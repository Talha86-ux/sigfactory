# frozen_string_literal: true

# The contract writes nothing when no conformance ran and when its
# conformance could not run on the gems of the lock.

require "minitest/autorun"
require_relative "../../../contract_case"

class GlobalIdTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("global_id", text: BEFORE)
  end

  def test_a_rails_that_is_not_installed_leaves_the_signatures_as_they_are
    reason = "the locked railties 0.0.0 is not installed as a gem"
    assert_equal [BEFORE, { unresolved: reason }], written("global_id", text: BEFORE, observations: { unresolved: reason })
  end
end

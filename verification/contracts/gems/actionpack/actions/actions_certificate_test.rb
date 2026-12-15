# frozen_string_literal: true

# Holds the certificate of the action contract to what it is for: Lean
# accepts the notes that the contract gives for the selectors of a
# controller, and refuses a note that says the callback runs where the
# selectors skip the action, or that the record is required where the
# finder may give nil. Each case runs `certify` and Lean on a made-up
# output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class ActionsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def controller(mode: "only", via: "find_by!", entries: [["show", true, "::Item"], ["index", false, "::Item?"]])
    { owner: "ItemsController", mode:, names: mode == "all" ? [] : ["show"], finder: { owner: "Item", via: },
      entries: entries.map { |name, runs, type| { name:, runs:, type: } } }
  end

  def accepted(**) = certified("actions", report: { controllers: [controller(**)] }, signatures: "")

  def test_the_notes_of_each_selector_are_accepted
    assert_equal [true, ""], accepted
    assert accepted(mode: "except", entries: [["show", false, "::Item?"], ["index", true, "::Item"]]).first
    assert accepted(mode: "all", entries: [["show", true, "::Item"], ["index", true, "::Item"]]).first
    assert accepted(via: "find_by", entries: [["show", true, "::Item?"], ["index", false, "::Item?"]]).first
  end

  def test_a_callback_said_to_run_on_a_skipped_action_is_refused
    taken, printed = accepted(entries: [["show", true, "::Item"], ["index", true, "::Item?"]])
    refute taken
    refute_empty printed
  end

  def test_a_record_required_where_the_callback_skips_is_refused
    refute accepted(entries: [["show", true, "::Item"], ["index", false, "::Item"]]).first
  end

  def test_a_record_required_from_a_finder_that_may_give_nil_is_refused
    refute accepted(via: "find_by", entries: [["show", true, "::Item"]]).first
  end


  # A controller of as many actions as MANY, with a callback on all of them
  # but the last.
  NAMES = (1..MANY).map { "action_#{_1}" }.freeze

  def wide(entries)
    row = { owner: "ItemsController", mode: "only", names: NAMES[0..-2], finder: { owner: "Item", via: "find_by!" },
            entries: entries.map { |name, runs, type| { name:, runs:, type: } } }
    certified("actions", report: { controllers: [row] }, signatures: "")
  end

  def entries = NAMES[0..-2].map { [_1, true, "::Item"] } + [[NAMES.last, false, "::Item?"]]

  def test_a_controller_of_many_actions_is_accepted
    assert_equal [true, ""], wide(entries)
  end

  def test_a_callback_said_to_run_on_the_skipped_action_among_many_is_refused
    refute wide(entries[0..-2] + [[NAMES.last, true, "::Item?"]]).first
  end
end

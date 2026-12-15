# frozen_string_literal: true

# What the contract says on a made-up parcel model of a booted copy: the
# code that the callbacks of the chains its conformance saw reach, and
# nothing for a chain it did not see; it says nothing for a run with no
# booted copy, and nothing when no conformance ran. It adds no signature.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "unsaved_callbacks"

class UnsavedCallbacksTest < Minitest::Test
  include Contracts::ContractCase

  TEXT = "class ::Parcel\nend\n"
  FILES = { "app/models/parcel.rb" => <<~RUBY }.freeze
    class Parcel < ApplicationRecord
      validate :weight_known
      after_initialize :fill

      def weight_known = check(weight)
      def check(value) = value
      def fill = nil
    end
  RUBY

  MODEL = {
    owner: "Parcel", table: "parcels", path: "app/models/parcel.rb", columns: [],
    hooks: [{ "chain" => "validate", "kind" => "before", "method" => "weight_known" },
            { "chain" => "initialize", "kind" => "after", "method" => "fill" }],
    defined: { "weight_known" => { "path" => "app/models/parcel.rb", "line" => 5 },
               "check" => { "path" => "app/models/parcel.rb", "line" => 6 },
               "fill" => { "path" => "app/models/parcel.rb", "line" => 7 } }
  }.freeze

  ALL = [%w[validate before], %w[initialize after], %w[save before]].freeze

  def said(chains: ALL, models: [MODEL])
    text, report = written("unsaved_callbacks", text: TEXT, files: FILES, report: { models: }, sources: {}, seen: { chains: })
    assert_equal TEXT, text
    report
  end

  def test_it_names_the_code_the_seen_chains_reach
    report = said
    assert_equal [["validate > weight_known", 5], ["after_initialize > fill", 7], ["validate > weight_known > check", 6]],
                 report.fetch(:reached).map { [_1[:through], _1[:first]] }
    assert_equal ALL, report.fetch(:chains)
  end

  def test_a_chain_the_conformance_did_not_see_is_left_out
    assert_equal ["after_initialize > fill"], said(chains: [%w[initialize after]]).fetch(:reached).map { _1[:through] }
  end

  def test_a_run_with_no_booted_copy_says_nothing
    assert_equal [TEXT, {}], written("unsaved_callbacks", text: TEXT, files: FILES, report: { models: [MODEL.except(:hooks, :defined)] })
  end

  def test_no_conformance_says_nothing
    assert_equal [TEXT, { unresolved: "no conformance ran" }], written("unsaved_callbacks", text: TEXT, files: FILES, report: { models: [MODEL] })
  end
end

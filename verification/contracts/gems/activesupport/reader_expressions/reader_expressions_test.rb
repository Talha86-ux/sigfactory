# frozen_string_literal: true

# What the contract types on a made-up parcel model, and that it writes
# nothing when no conformance ran or when its conformance found other
# files loaded than the ones it stands on.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "reader_expressions"

class ReaderExpressionsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = <<~RBS
    class ::Parcel
      def label: () -> ::String?
      def weight: () -> ::Integer?
      def stamps: () -> ::Integer
      def sender: () -> ::Sender
    end
    class ::Sender
      def name: () -> ::String
    end
  RBS

  MODEL = <<~RUBY
    class Parcel < ApplicationRecord
      def labeled? = label.present?
      def words = label.split(",")
      def sender_named? = sender.name.present?
      def spare
        weight.nil? ? nil : [weight - stamps, 0].max
      end
      def by_space = label.split(" ", 2)
      def stamps = 3

      private

      def hidden? = label.present?
    end
  RUBY

  FILES = { "app/models/parcel.rb" => MODEL }.freeze
  MODELS = [{ owner: "Parcel", blocked: [] }].freeze

  def readers(models = MODELS) = Contracts::ReaderExpressions.readers(BEFORE, FILES, models)

  def test_the_readers_of_one_expression_are_typed
    assert_equal [%w[labeled? present? bool], %w[words split ::Array[::String]], %w[sender_named? present? bool],
      ["spare", "guarded_difference", "::Integer?"]], readers.map { _1.values_at(:name, :operation, :result) }
    spare = readers.last
    assert_equal [[["::Integer", "nil"], ["::Integer"]], 0, "weight"], spare.values_at(:operands, :floor, :reread)
    assert_equal [["app/models/parcel.rb", 2], 5], [readers.first.values_at(:path, :line), spare[:line]]
  end

  def test_the_signatures_follow_the_readers
    assert_equal <<~RBS, Contracts::ReaderExpressions.extension(BEFORE, readers)
      class ::Object
        def present?: () -> bool
      end
      class ::Parcel
        def labeled?: () -> bool
        def words: () -> ::Array[::String]
        def sender_named?: () -> bool
        def spare: () -> ::Integer?
      end
    RBS
  end

  def test_a_declared_present_is_not_declared_again
    declared = "#{BEFORE}class ::Object\n  def present?: () -> bool\nend\n"
    refute_includes Contracts::ReaderExpressions.extension(declared, readers), "class ::Object"
  end

  def test_a_model_that_blocks_present_is_left_as_it_is
    assert_empty readers([{ owner: "Parcel", blocked: ["present?"] }])
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("reader_expressions", text: BEFORE, files: FILES, report: { models: MODELS })
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/active_support/core_ext/object/blank.rb of activesupport-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }],
      written("reader_expressions", text: BEFORE, files: FILES, report: { models: MODELS }, observations: { unresolved: reason })
  end
end

# frozen_string_literal: true

# What the contract writes on a made-up parcel file: blank? and the
# prefixes in one String block, then clamp, as the stage before the move
# wrote them; the slices and clamp alone where the lines of blank? do not
# stand, where the examples ask for no blank?; and nothing when no
# conformance ran or when it found other files loaded than the ones the
# contract stands on.

require "minitest/autorun"
require_relative "../../../contract_case"
# The probe measures the uses with the checker of the pipeline.
require_relative "../../../../application/portable"

class ScalarsTest < Minitest::Test
  include Contracts::ContractCase

  BEFORE = "class ::Parcel\nend\n"
  SOURCES = { "lib/active_support/core_ext/object/blank.rb" => { gem: "activesupport-0.0.0", sha256: "f" * 64 } }.freeze
  PARCEL = <<~RUBY
    class Parcel
      def code = label[0, 3]
      def short = label[0, 1]
      def again = name[0, 3]
      def later = label[1, 3]
      def far = label[0, -1]
    end
  RUBY

  CLAMP = <<~RBS
    class ::Integer
      def clamp: (::Integer?, ::Integer?) -> ::Integer
               | ...
    end
  RBS

  def written_for(files) = written("scalars", text: BEFORE, files:, sources: SOURCES, parts: [:blank], seen: {})

  def test_blank_and_the_prefixes_share_one_string_block
    text, report = written_for("app/models/parcel.rb" => PARCEL)
    assert_equal BEFORE + <<~RBS + CLAMP, text
      class ::String
        def blank?: () -> bool
        def []: (0, 1) -> ::String
          | (0, 3) -> ::String
          | ...
      end
    RBS
    assert_equal [[2, 3], [3, 1], [4, 3]], report.fetch(:prefixes).map { _1.values_at(:line, :length) }
    assert report.fetch(:written)
  end

  def test_with_no_prefix_the_string_block_holds_blank_alone
    text, report = written_for("app/models/parcel.rb" => "class Parcel\nend\n")
    assert_equal "#{BEFORE}class ::String\n  def blank?: () -> bool\nend\n#{CLAMP}", text
    assert_empty report.fetch(:prefixes)
  end

  def test_without_the_blank_lines_the_slices_and_clamp_are_still_written
    text, report = written("scalars", text: BEFORE, files: { "app/models/parcel.rb" => PARCEL }, sources: {}, seen: {})
    assert_equal BEFORE + <<~RBS + CLAMP, text
      class ::String
        def []: (0, 1) -> ::String
          | (0, 3) -> ::String
          | ...
      end
    RBS
    assert_equal [], report.fetch(:parts)
  end

def test_without_the_blank_lines_the_examples_hold_on_what_was_written
  text, report = written("scalars", text: BEFORE, files: { "app/models/parcel.rb" => PARCEL }, sources: {}, seen: {})
  assert_equal 3, Contracts::Scalars.probe(text, report.merge(written: true))
end

  def test_with_neither_blank_nor_a_prefix_only_clamp_is_written
    text, = written("scalars", text: BEFORE, files: { "app/models/parcel.rb" => "class Parcel\nend\n" }, sources: {}, seen: {})
    assert_equal BEFORE + CLAMP, text
  end

  def test_no_conformance_leaves_the_signatures_as_they_are
    assert_equal [BEFORE, { unresolved: "no conformance ran" }], written("scalars", text: BEFORE, files: { "app/models/parcel.rb" => PARCEL })
  end

  def test_other_loaded_files_leave_the_signatures_as_they_are
    reason = "lib/active_support/core_ext/object/blank.rb of activesupport-0.0.0 differs from the locked archive"
    assert_equal [BEFORE, { unresolved: reason }], written("scalars", text: BEFORE, observations: { unresolved: reason })
  end
end

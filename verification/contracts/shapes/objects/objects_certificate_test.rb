# frozen_string_literal: true

# Holds the certificate of the object contract to what it is for: Lean
# accepts each reader whose written type is its slot's type on every exit
# of the helper, and refuses a reader written with another type, a helper
# written with another tuple, and an exit that the read found shorter,
# whose missing slot Ruby fills with nil. Each case runs `certify` and
# Lean on a made-up output folder, so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../contract_case"

class ObjectsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  ROW = {
    owner: "Bowl", helper: "describe", input: "::Array[::String]",
    slots: { "@caption" => "::String", "@empty" => "bool" },
    readers: { "caption" => "@caption", "empty?" => "@empty" },
    exits: [{ line: 13, types: ["::String", "bool"] }, { line: 11, types: ["::String", "bool"] }]
  }.freeze

  def signatures(caption: "::String", empty: "bool", tuple: "[::String, bool]") = <<~RBS
    class ::Bowl
      @caption: ::String
      @empty: bool
      def initialize: (::Array[::String]) -> void
      def caption: () -> #{caption}
      def empty?: () -> #{empty}
      private
      def describe: (::Array[::String]) -> #{tuple}
    end
  RBS

  def accepted(row: ROW, **types) = certified("objects", report: { rows: [row] }, signatures: signatures(**types))

  def test_each_reader_on_each_exit_is_accepted
    assert_equal [true, ""], accepted
  end

  def test_a_reader_written_with_another_type_is_refused
    taken, printed = accepted(empty: "::String")
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_helper_written_with_another_tuple_is_refused
    refute accepted(tuple: "[::String, ::String]").first
  end

  def test_a_short_exit_is_refused
    refute accepted(row: ROW.merge(exits: [{ line: 11, types: ["::String"] }])).first
  end

  def test_a_reader_that_the_rbs_lost_is_not_certified
    assert_raises(RuntimeError) { certified("objects", report: { rows: [ROW] }, signatures: "class ::Bowl\nend\n") }
  end


  # A helper that fills as many slots as MANY, read by as many readers.
  SLOTS = (1..MANY).map { "@slot_#{_1}" }.freeze

  def wide(reader_type: "::String")
    row = { owner: "Bowl", helper: "describe", input: "::Array[::String]",
            slots: SLOTS.to_h { [_1, "::String"] }, readers: SLOTS.to_h { [_1.delete_prefix("@"), _1] },
            exits: [{ line: 11, types: SLOTS.map { "::String" } }] }
    readers = SLOTS.map { |slot| "  def #{slot.delete_prefix('@')}: () -> #{slot == SLOTS.last ? reader_type : '::String'}\n" }.join
    signatures = "class ::Bowl\n#{SLOTS.map { "  #{_1}: ::String\n" }.join}#{readers}  private\n" \
      "  def describe: (::Array[::String]) -> [#{SLOTS.map { '::String' }.join(', ')}]\nend\n"
    certified("objects", report: { rows: [row] }, signatures:)
  end

  def test_a_helper_of_many_slots_is_accepted
    assert_equal [true, ""], wide
  end

  def test_a_reader_with_another_type_among_many_is_refused
    refute wide(reader_type: "bool").first
  end
end

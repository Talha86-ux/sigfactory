# frozen_string_literal: true

# Holds the certificate of the scalar contract to what it is for: Lean
# accepts the String#[] overloads that the written RBS gives for the
# lengths the read of the files found, and refuses an overload with an
# offset other than zero, a negative length, a return that is not a
# String, and a length that the files do not use or that the RBS lost.
# Each case runs `certify` and Lean on a made-up output folder, so it
# needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"

class ScalarsCertificateTest < Minitest::Test
  include Contracts::ContractCase

  PREFIXES = [{ path: "app/models/parcel.rb", line: 2, length: 3 }, { path: "app/models/parcel.rb", line: 3, length: 1 },
              { path: "app/models/parcel.rb", line: 4, length: 3 }].freeze

  def signatures(arms) = "class ::String\n  def blank?: () -> bool\n  def []: #{(arms + ['...']).join("\n    | ")}\nend\n"

  def accepted(arms, prefixes: PREFIXES) = certified("scalars", report: { prefixes: }, signatures: signatures(arms))

  def test_the_written_prefixes_are_accepted
    assert_equal [true, ""], accepted(["(0, 1) -> ::String", "(0, 3) -> ::String"])
  end

  def test_an_offset_past_the_start_is_refused
    taken, printed = accepted(["(0, 1) -> ::String", "(1, 3) -> ::String"])
    refute taken
    assert_includes printed, "is false"
  end

  def test_a_return_that_is_not_a_string_is_refused
    refute accepted(["(0, 1) -> ::String", "(0, 3) -> ::String?"]).first
  end

  def test_a_negative_length_is_refused
    refute accepted(["(0, -1) -> ::String"], prefixes: [{ path: "app/models/parcel.rb", line: 2, length: -1 }]).first
  end

  def test_a_length_that_the_rbs_lost_is_refused
    refute accepted(["(0, 1) -> ::String"]).first
  end

  def test_a_length_that_the_files_do_not_use_is_refused
    refute accepted(["(0, 1) -> ::String", "(0, 3) -> ::String", "(0, 4) -> ::String"]).first
  end

  def test_an_overload_that_is_no_slice_is_not_certified
    assert_raises(RuntimeError) { accepted(["(::Integer) -> ::String"]) }
  end


  # As many lengths as MANY, each read at its own place in the files.
  LENGTHS = (1..MANY).to_a.freeze
  WIDE = LENGTHS.map { { path: "app/models/parcel.rb", line: _1, length: _1 } }.freeze

  def test_many_lengths_are_accepted
    assert_equal [true, ""], accepted(LENGTHS.map { "(0, #{_1}) -> ::String" }, prefixes: WIDE)
  end

  def test_a_length_lost_among_many_is_refused
    refute accepted(LENGTHS.drop(1).map { "(0, #{_1}) -> ::String" }, prefixes: WIDE).first
  end
end

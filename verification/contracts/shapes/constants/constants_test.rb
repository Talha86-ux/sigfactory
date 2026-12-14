# frozen_string_literal: true

# What the contract writes for a made-up model: a literal or a frozen
# container of one kind of literal gets its type, any other value is
# declared untyped, and a constant that other code may write gets nothing.

require "minitest/autorun"
require_relative "../../contract_case"
require_relative "constants"

class ConstantsTest < Minitest::Test
  include Contracts::ContractCase

  def render(initializer, extra: "")
    files = { "app/models/parcel.rb" => "class Parcel < ApplicationRecord\nSTAMPS = #{initializer}\nend\n#{extra}" }
    written("constants", files:, report: { models: [{ owner: "Parcel" }] })
  end

  def test_literals_and_frozen_containers_get_their_type
    assert_equal "::Parcel::STAMPS: ::Integer\n", render("1").first
    assert_equal "::Parcel::STAMPS: ::Array[::String]\n", render("['red', 'blue'].freeze").first
    assert_equal "::Parcel::STAMPS: ::Hash[::Symbol, ::Integer]\n", render("{a: 2}.freeze").first
    _, report = render("1")
    assert_equal [["Parcel", "STAMPS", "::Integer"]], report[:rows].map { _1.values_at(:owner, :name, :type).map(&:to_s) }
  end

  # The module this contract was moved from wrote the same line; its test
  # said it wrote nothing, and failed.
  def test_another_value_is_declared_untyped
    ["['red']", "['red', 2].freeze", "[*other].freeze", "{**other}.freeze", "load_stamps"].each do |source|
      text, report = render(source)
      assert_equal "::Parcel::STAMPS: untyped\n", text, source
      assert_equal "unsupported initializer", report[:rows].first[:reason]
    end
  end

  def test_a_constant_that_other_code_may_write_gets_nothing
    ["Parcel::STAMPS = 9", "Parcel::STAMPS ||= 9", "Parcel::STAMPS, Flag = 9, true",
     "Parcel.const_set(:STAMPS, 9)", "Parcel.send(:remove_const, :STAMPS)", "Parcel.const_set(name, 9)",
     "Parcel.private_constant :STAMPS"].each do |code|
      text, report = render("['red'].freeze", extra: code)
      assert_empty text, code
      assert_nil report[:rows].first[:type]
      assert_equal "possible reassignment or visibility change", report[:rows].first[:reason]
    end
  end
end

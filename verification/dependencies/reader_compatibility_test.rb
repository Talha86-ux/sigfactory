# frozen_string_literal: true

require "minitest/autorun"
require_relative "reader_compatibility"

class ReaderCompatibilityTest < Minitest::Test
  def test_union_refinements
    assert ReaderCompatibility.accepts?("bool", "false")
    assert ReaderCompatibility.accepts?("::String | bool | nil", "::String | true")
    refute ReaderCompatibility.accepts?("true", "bool")
    refute ReaderCompatibility.accepts?("::String | nil", "::Integer")
  end

  def test_equally_sized_parameters_can_change_calls
    optional = { "parameters" => [["key", "label"]] }
    required = { "parameters" => [["keyreq", "label"]] }
    renamed = { "parameters" => [["key", "code"]] }
    refute_equal ReaderCompatibility.shape(optional), ReaderCompatibility.shape(required)
    refute_equal ReaderCompatibility.shape(optional), ReaderCompatibility.shape(renamed)
  end
end

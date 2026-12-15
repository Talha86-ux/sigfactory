# frozen_string_literal: true

# Holds the required parameter reader to the name of a def's one required
# positional parameter, and to nil for every other parameter list.

require "minitest/autorun"
require "prism"
require_relative "required_parameter"

class RequiredParameterTest < Minitest::Test
  def definition(text) = Prism.parse(text).value.statements.body.first

  def test_the_one_required_positional_parameter
    assert_equal :text, RequiredParameter.of(definition("def parse(text) = text"))
    ["def parse = 1", "def parse(a, b) = a", "def parse(a = 1) = a", "def parse(*a) = a", "def parse(a:) = a",
     "def parse(a, &b) = a", "def parse((a, b)) = a"].each { assert_nil RequiredParameter.of(definition(_1)), _1 }
  end
end

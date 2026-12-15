# frozen_string_literal: true

# Holds the literal class reader to the class of each scalar literal, and
# to nil for a node that is no scalar literal.

require "minitest/autorun"
require "prism"
require_relative "literal_classes"

class LiteralClassesTest < Minitest::Test
  def node(text) = Prism.parse(text).value.statements.body.first

  def test_each_scalar_literal_names_its_class
    { "1" => "::Integer", "1.5" => "::Float", "/a/" => "::Regexp", "true" => "bool", "false" => "bool",
      "nil" => "nil", "'a'" => "::String", ":a" => "::Symbol" }.each do |text, name|
      assert_equal name, LiteralClasses.scalar(node(text)), text
    end
  end

  def test_anything_else_has_no_class
    ["[1]", "{ a: 1 }", "\"a\#{b}\"", "A", "a", "1r", "1..2"].each { assert_nil LiteralClasses.scalar(node(_1)), _1 }
  end
end

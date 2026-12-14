# frozen_string_literal: true

# The class of a literal, which the constant contract
# (contracts/shapes/constants/) and several value and query stages read.
# The constant stage itself moved to that folder.

require_relative "../models/portable_schema"

module PortableConstants
  def self.scalar(node)
    case node
    when Prism::IntegerNode then "::Integer"
    when Prism::FloatNode then "::Float"
    when Prism::RegularExpressionNode then "::Regexp"
    when Prism::TrueNode, Prism::FalseNode then "bool"
    when Prism::NilNode then "nil"
    when Prism::StringNode then "::String"
    when Prism::SymbolNode then "::Symbol"
    end
  end
end

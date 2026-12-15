# frozen_string_literal: true

# The class of a scalar literal, as RBS names it: the one class whose
# objects the literal makes, bool for true and false, and nil for nil.
#
# Boundary: it reads one Prism node and knows nothing of where it sits.

require "prism"

module LiteralClasses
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

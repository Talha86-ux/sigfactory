# frozen_string_literal: true

require "prism"

# Two reads of a method body that the numeric parsers use: a call of a
# name on a plain local, and an `if` that only returns. These helpers read
# syntax only. The contract decides which calls it accepts.
module PortableTally
  def self.call?(node, receiver, name)
    node.is_a?(Prism::CallNode) && node.name == name && !node.safe_navigation? &&
      node.receiver.is_a?(Prism::LocalVariableReadNode) && node.receiver.name == receiver &&
      node.receiver.depth.zero?
  end

  def self.returns?(node)
    node.is_a?(Prism::IfNode) && !node.subsequent &&
      node.statements&.body&.one? && node.statements.body.first.is_a?(Prism::ReturnNode)
  end
end

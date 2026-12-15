# frozen_string_literal: true

require "prism"

# The two reads of a method body that the tally contract
# (contracts/shapes/tally), the numeric stage, and the formatting contract
# share: a call of a name on a plain local, and an `if` that only returns.
# These helpers read syntax only. The tally contract decides which calls it accepts.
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

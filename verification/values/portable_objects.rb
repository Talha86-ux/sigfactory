# frozen_string_literal: true

# The one parameter of a method, which the object contract and the stages
# after it (tally, numeric, format) each ask of a method they read. The
# object contract itself is a folder now: contracts/shapes/objects. This
# reader stays here because those stages call it by this name.

require "prism"

module PortableObjects
  # The name of a method's one required positional parameter, or nil when
  # it has any other parameter list.
  def self.parameter(definition)
    params = definition.parameters
    return unless params&.compact_child_nodes&.one?
    input = params.requireds.first
    input.name if input.is_a?(Prism::RequiredParameterNode)
  end
end

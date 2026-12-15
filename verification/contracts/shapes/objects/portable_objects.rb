# frozen_string_literal: true

# Read the single parameter that the object and collection contracts share.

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

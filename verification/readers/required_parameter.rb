# frozen_string_literal: true

# The one required positional parameter of a def, for a method that
# takes its whole input as one plain argument.
#
# Boundary: it reads one Prism def node and knows nothing of where it sits.

require "prism"

module RequiredParameter
  # The name of a method's one required positional parameter, or nil when
  # it has any other parameter list.
  def self.of(definition)
    params = definition.parameters
    return unless params&.compact_child_nodes&.one?
    input = params.requireds.first
    input.name if input.is_a?(Prism::RequiredParameterNode)
  end
end

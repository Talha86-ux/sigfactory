# frozen_string_literal: true

# Check inheritance on an empty cop. No project files or configuration
# are needed to ask Ruby which method the subclass sees.

require_relative "../../../conformance"

Contracts::Conformance.run("cop_base", application: false, plan: :required) do |check|
  require "rubocop"
  base = RuboCop::Cop::Base
  child = check.observing { Class.new(base) }
  method = child.public_instance_method(:add_offense)
  check.saw(inherited: child.superclass == base && method.owner == base,
    parameters: method.parameters.map { |kind, name| kind == :key ? "key:#{name}" : kind.to_s })
end

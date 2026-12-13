# frozen_string_literal: true

# This process has not required JSON or initialized the verifier's bundle.
# Pin the target's JSON and other runtime dependencies before using them.
activation, input, output, target, *entries = ARGV
require_relative "archive_activation"
pins = ArchiveActivation.activate(activation)
require_relative "isolated_dependency"
plan = target == "--plan" ? JSON.parse(File.read(entries.fetch(0))) : { target => entries }
IsolatedDependency.run(input, output, plan, activation: pins)

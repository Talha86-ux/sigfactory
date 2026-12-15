# frozen_string_literal: true

# Exercise the verifier's Prism against its own schema. A dependency run
# also checks the locked source digests before it calls the same readers.
require "prism"
require_relative "../contracts/conformance"
require_relative "dependency_prism_nodes"

Contracts::Conformance.run("dependency_prism_nodes", application: false) do |check|
  root = Gem.loaded_specs.fetch("prism").full_gem_path
  nodes = DependencyPrismNodes.fields(File.read(File.join(root, "config.yml")))
  check.observing do
    result = DependencyPrismNodes.check_readers(nodes, File.join(root, "lib/prism/node.rb"))
    check.holds("the examples exercise node field readers") { result.fetch(:sampled_fields).any? }
  end
end

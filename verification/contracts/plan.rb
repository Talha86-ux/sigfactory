# frozen_string_literal: true

# Prints the plan of one contract's conformance for one application: the
# digest of its lock and the evidence of each file the contract stands
# on, or why one does not stand on this lock, and what the contract asks
# about the application's own files (`asks`).
#
#   ruby plan.rb CONTRACT APPLICATION CACHE

require_relative "contracts"

name, root, cache = ARGV
abort "usage: plan.rb CONTRACT APPLICATION CACHE" unless cache && ARGV.size == 3
contract = Contracts.all.find { _1.name == name } or abort "no contract is named #{name}"
puts JSON.pretty_generate(contract.implementation.plan(File.binread(File.join(root, "Gemfile.lock")), cache, root))

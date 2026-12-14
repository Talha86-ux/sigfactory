# frozen_string_literal: true

# Prints the plan of one contract's conformance for one lock: the lock's
# digest and the evidence of each file the contract stands on, or why one
# does not stand on this lock.
#
#   ruby plan.rb CONTRACT Gemfile.lock CACHE

require_relative "contracts"

name, lock, cache = ARGV
abort "usage: plan.rb CONTRACT Gemfile.lock CACHE" unless cache && ARGV.size == 3
contract = Contracts.all.find { _1.name == name } or abort "no contract is named #{name}"
puts JSON.pretty_generate(contract.implementation.plan(File.binread(lock), cache))

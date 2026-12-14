# frozen_string_literal: true

# Prints the folder contracts for the shell scripts that run them, so no
# script names a contract.
#
#   ruby list.rb [Gemfile.lock]
#     a line for each contract: its name, its folder, and its Lean model
#     or nothing, with a tab between two. With a lock, a contract of a gem
#     the lock does not hold is left out, and an order that cannot be
#     kept stops the run here, before any conformance.

require_relative "contracts"

contracts =
  case ARGV
  in [] then Contracts.all
  in [lock] then Contracts.for(File.read(lock)).tap { Contracts.ordered(_1) }
  else abort "usage: list.rb [Gemfile.lock]"
  end
contracts.each { puts [_1.name, _1.folder, _1.model].join("\t") }

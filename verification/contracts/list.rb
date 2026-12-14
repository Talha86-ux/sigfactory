# frozen_string_literal: true

# Prints the folder contracts for the shell scripts that run them, so no
# script names a contract.
#
#   ruby list.rb [Gemfile.lock]
#     a line for each contract: its name, its folder, its Lean model or
#     "-", and what its conformance reads ("cases", "plan", both with a
#     comma, or "-" for a contract with no conformance or one that reads
#     neither), with a tab between two. With a lock, a contract of a gem
#     the lock does not hold is left out, and an order that cannot be
#     kept stops the run here, before any conformance.

require_relative "contracts"

contracts =
  case ARGV
  in [] then Contracts.all
  in [lock] then Contracts.for(File.read(lock)).tap { Contracts.ordered(_1) }
  else abort "usage: list.rb [Gemfile.lock]"
  end
contracts.each do |contract|
  reads = []
  if contract.conformance
    reads << "cases" if contract.cases?
    reads << "plan" unless contract.implementation.premises.empty?
  end
  # Bash's read folds an empty field between two tabs, so none is empty.
  puts [contract.name, contract.folder, contract.model || "-", reads.empty? ? "-" : reads.join(",")].join("\t")
end

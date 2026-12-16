# frozen_string_literal: true

# Prints the folder contracts for the shell scripts that run them, so no
# script names a contract.
#
#   ruby list.rb [Gemfile.lock]
#     a line for each contract: its name, its folder, its Lean model or
#     "-", and what its conformance needs, with a tab between two. The
#     needs are words with a comma between two: "cases" (the cases its
#     model prints), "plan" (the files the contract stands on), "target"
#     (the target's own bundle), "application" (the application of the
#     run, booted), "boots-memory" and "boots-plain" (it boots the shop
#     first with a database in memory or none, and nothing before: see
#     Folder#boots), and "archives" (the lock and the folder
#     of locked archives, to install gems from), or "-" for a contract
#     with no conformance or one that needs none of them. With a lock, a contract
#     of a gem the lock does not hold is left out, and an order that
#     cannot be kept stops the run here, before any conformance.
#
#   ruby list.rb --index
#     the page that lists every contract for a reader (index.rb), which
#     INDEX.md holds.

require_relative "contracts"

if ARGV == ["--index"]
  require_relative "index"
  print Contracts::Index.text
  exit
end

contracts =
  case ARGV
  in [] then Contracts.all
  in [lock] then Contracts.for(File.read(lock)).tap { Contracts.ordered(_1, among: Contracts.all) }
  else abort "usage: list.rb [Gemfile.lock] | list.rb --index"
  end
contracts.each do |contract|
  reads = []
  if contract.conformance
    reads << "cases" if contract.cases?
    reads << "plan" unless contract.implementation.premises.empty? && contract.implementation.parts.empty?
    reads << "target" if contract.implementation.conformance_gems == :target
    reads << "application" if contract.implementation.conformance_gems == :application
    reads << "archives" if contract.implementation.conformance_gems == :archives
    # A conformance that boots the shop as the others of its kind do runs in
    # a child of one booted process (dependencies/conformance_server.rb).
    boots = contract.boots unless contract.implementation.conformance_gems == :application
    reads << "boots-#{boots}" if boots
  end
  # Bash's read folds an empty field between two tabs, so none is empty.
  puts [contract.name, contract.folder, contract.model || "-", reads.empty? ? "-" : reads.join(",")].join("\t")
end

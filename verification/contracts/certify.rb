# frozen_string_literal: true

# Writes the certificate of one contract for one run: the Lean file that
# the contract's `certify` gives from the contract's folder of that run.
#
#   ruby certify.rb CONTRACT FOLDER
#     writes FOLDER/Checks.lean, or nothing when the contract has no `certify`.
#     Prints the Lean models that the file needs, in the order to build them.

require_relative "contracts"

name, folder = ARGV
abort "usage: certify.rb CONTRACT FOLDER" unless name && folder && ARGV.size == 2
contract = Contracts.all.find { _1.name == name } or abort "no contract is named #{name}"
text = contract.implementation.certificate(folder)
if text
  File.write(File.join(folder, "Checks.lean"), text)
  puts Contracts.models(contract)
end

# frozen_string_literal: true

# Writes the certificate of one contract for one run: the Lean file that
# the contract's `certify` gives from the contract's folder of that run.
#
#   ruby certify.rb CONTRACT FOLDER
#     writes FOLDER/Checks.lean, or nothing when the contract has no `certify`,
#     and prints the LEAN_PATH for the file: the folders of the models it
#     imports, built once a run under SIGFACTORY_LEAN_BUILD (lean_build.rb).
#     The build is made here, in the process that already loaded the
#     contracts, so a run starts no second Ruby for each certificate.

require_relative "contracts"
require_relative "lean_build"

name, folder = ARGV
abort "usage: certify.rb CONTRACT FOLDER" unless name && folder && ARGV.size == 2
abort "#{Contracts::LeanBuild::KEPT} names no folder: the build would go when this process ends" if ENV.fetch(Contracts::LeanBuild::KEPT, "") == ""
contracts = Contracts.all
contract = contracts.find { _1.name == name } or abort "no contract is named #{name}"
text = contract.implementation.certificate(folder)
if text
  File.write(File.join(folder, "Checks.lean"), text)
  begin
    puts Contracts::LeanBuild.of(contract, contracts)
  rescue Contracts::LeanBuild::Failed => e
    abort e.message
  end
end

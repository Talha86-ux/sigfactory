# frozen_string_literal: true

# What the tests of a contract need: what the contract writes for a
# made-up run, and whether Lean accepts the certificate that the contract
# gives for a made-up report and made-up signatures. A certificate must
# fail when its subject is taken away, and each contract shows that with
# cases of its own. `certified` needs `lean`; neither needs an application.

require "json"
require "open3"
require "tmpdir"
require_relative "contracts"

module Contracts
  module ContractCase
    MODELS = {}

    # The folder that holds the built Lean model of a contract, built once a run.
    def self.model(folder)
      MODELS[folder.name] ||= begin
        build = Dir.mktmpdir
        Minitest.after_run { FileUtils.remove_entry(build) }
        output, status = Open3.capture2e("lean", "-o", File.join(build, "#{folder.constant}.olean"), folder.model)
        raise "#{folder.model} does not build:\n#{output}" unless status.success?
        build
      end
    end

    def contract(name) = Contracts.all.find { _1.name == name } || raise("no contract is named #{name}")

    # The signatures and the report that the contract gives for a run with
    # these signatures before it, these files, this report of the stages
    # before, and this document from its conformance. It has no lock, so
    # it is for the runs where the contract stops or adds nothing.
    def written(name, text: "", files: {}, report: {}, observations: nil)
      Dir.mktmpdir do |folder|
        File.write(File.join(folder, "observations.json"), JSON.generate(observations)) if observations
        contract(name).implementation.render(Run.new(files:, report:, text:, folder:))
      end
    end

    # Whether Lean accepts the certificate of the contract for a run that
    # wrote these signatures with this report, with what Lean printed.
    def certified(name, report:, signatures:)
      folder = contract(name)
      Dir.mktmpdir do |output|
        File.write(File.join(output, "report.json"), JSON.generate({ written: true }.merge(report)))
        File.write(File.join(output, "signature.rbs"), signatures)
        checks = File.join(output, "Checks.lean")
        File.write(checks, folder.implementation.certificate(output))
        printed, status = Open3.capture2e({ "LEAN_PATH" => ContractCase.model(folder) }, "lean", checks)
        [status.success?, printed]
      end
    end
  end
end

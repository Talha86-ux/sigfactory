# frozen_string_literal: true

# What the test of a certificate needs: whether Lean accepts the
# certificate that a contract gives for a made-up report and made-up
# signatures. A certificate must fail when its subject is taken away, and
# each contract shows that with cases of its own. It needs `lean` and no
# application.

require "json"
require "open3"
require "tmpdir"
require_relative "contracts"

module Contracts
  module CertificateCase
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

    # Whether Lean accepts the certificate of the contract for this report
    # and these signatures, with what Lean printed.
    def certified(name, report:, signatures:)
      folder = Contracts.all.find { _1.name == name }
      Dir.mktmpdir do |output|
        File.write(File.join(output, "report.json"), JSON.generate(report))
        File.write(File.join(output, "signature.rbs"), signatures)
        checks = File.join(output, "Checks.lean")
        File.write(checks, folder.implementation.certificate(output))
        printed, status = Open3.capture2e({ "LEAN_PATH" => CertificateCase.model(folder) }, "lean", checks)
        [status.success?, printed]
      end
    end
  end
end

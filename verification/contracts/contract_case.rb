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

    # The size of a long input. A certificate must not pass or fail by the
    # size of the application, and 60 names in one theorem are more than
    # the elaborator's `decide` could walk.
    MANY = 60
    # A type text of more than 100 characters, such as an enum column's.
    LONG_TYPE = "(#{(1..12).map { "\"state_#{_1}\"" }.join(' | ')})?"

    # The folder that holds the built Lean models that the certificate of
    # a contract needs (its own, and those of the contracts it certifies
    # with), built once a run.
    def self.model(folder)
      MODELS[folder.name] ||= begin
        build = Dir.mktmpdir
        Minitest.after_run { FileUtils.remove_entry(build) }
        Contracts.models(folder).each do |model|
          compiled = File.join(build, "#{File.basename(model, '.lean')}.olean")
          output, status = Open3.capture2e({ "LEAN_PATH" => build }, "lean", "-o", compiled, model)
          raise "#{model} does not build:\n#{output}" unless status.success?
        end
        build
      end
    end

    # Runs the block with the contract standing on this evidence, whatever
    # the lock and the cache: the one place a test stands in for the
    # reading of archives.
    def self.standing(contract, sources, parts = [])
      return yield unless sources
      unknown = parts - contract.parts.keys
      raise ArgumentError, "#{contract.name} has no part named #{unknown.join(', ')}" unless unknown.empty?
      contract.define_singleton_method(:sources) { |*| sources }
      contract.define_singleton_method(:standing) { |*| parts.to_h { [_1, {}] } }
      begin
        yield
      ensure
        contract.singleton_class.remove_method(:sources)
        contract.singleton_class.remove_method(:standing)
      end
    end

    def contract(name) = Contracts.all.find { _1.name == name } || raise("no contract is named #{name}")

    # The signatures and the report that the contract gives for a run with
    # these signatures before it, these files, and this report of the
    # stages before. `root` is the folder of a made-up application, for a
    # contract that reads files outside the checked ones.
    #
    # A test has no lock and no cache of gem archives. `sources` is the
    # evidence that the contract stands on in this run, in their place,
    # and `seen` is what its conformance saw on that evidence. Without
    # `sources` the run is one where the contract stops or adds nothing.
    # `parts` names the parts of the contract (`stands_on ..., part:`)
    # that stand in this run; their evidence is among `sources`.
    # `observations` is the whole document of the conformance, for a
    # conformance that did not get as far as seeing anything.
    # `checked` is the files as the checker reads them at the contract's
    # place, for a contract that puts notes in them; the report gives the
    # notes as `annotations`, and `Contracts.annotated(checked,
    # annotations)` the files with them.
    # `models` is the sheets of the models at a place of the model
    # queries; the contract puts its keys and members on them.
    def written(name, text: "", files: {}, report: {}, root: nil, sources: nil, parts: [], seen: nil, observations: nil, checked: nil, models: nil)
      contract = contract(name).implementation
      Dir.mktmpdir do |folder|
        run = Run.new(root:, files:, report:, text:, folder:, lock: sources && "", checked:, models:)
        ContractCase.standing(contract, sources, parts) do
          observations ||= contract.plan(run.lock, run.cache, root).merge(seen:) if seen
          File.write(File.join(folder, "observations.json"), JSON.generate(observations)) if observations
          contract.render(run)
        end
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

# frozen_string_literal: true

# The one page that lists every folder contract: what each types, what it
# stands on, where its conformance runs, and what it takes for true. The
# page is written from the head words of each class, so it says what the
# pipeline runs and cannot fall behind it. `list.rb --index` prints it, and
# INDEX.md beside this file holds it; a test keeps the two the same.
#
# Boundary: this file reads the heads and the layout. It runs no contract
# and reads no lock, so the page lists the contracts of every gem.

require_relative "contracts"

module Contracts
  module Index
    RUNS_ON = {
      nil => "the gems that the conformances share",
      target: "the target's own bundle",
      application: "the application of the run, booted in its test environment",
      archives: "gems installed from the locked archives"
    }.freeze

    def self.text(contracts = Contracts.all, places = PLACES)
      order = Contracts.ordered(contracts, places)
      lines = [
        "# The contracts",
        "",
        "Every contract of this folder, in the order the pipeline runs them, from the head words of each class.",
        "`ruby verification/contracts/list.rb --index > verification/contracts/INDEX.md` writes this page, and a test holds the page to the heads: do not edit it.",
        "[README.md](README.md) says how a contract is written."
      ]
      order.each do |place, chain|
        next if chain.empty?
        lines << "" << "## After the stage `#{place}`"
        chain.each { lines.concat(entry(_1)) }
      end
      lines.join("\n") + "\n"
    end

    def self.entry(folder)
      contract = folder.implementation
      # The folder as a link from this page, which sits at the root of the layout.
      path = folder.folder[%r{(?:gems|shapes)/.+\z}]
      lines = ["", "### #{folder.name}", "", contract.about, ""]
      lines << "- Folder: [#{path}](#{path}/)#{", a rule about the shape of any application's code" unless folder.gem}"
      lines << "- Reads the signatures after: `#{contract.after}`"
      contract.premises.each do |gem, files|
        marked = files.values.sum(&:size)
        lines << "- Stands on #{gem}: #{count(marked, 'line')} of #{count(files.size, 'file')}#{', each text a part of its line' if (files.keys & contract.partial).any?}#{', which the conformance does not load' if (files.keys & contract.unloaded).any?}"
      end
      contract.parts.each do |part, gems|
        gems.each do |gem, files|
          marked = files.values.sum(&:size)
          lines << "- Its part `#{part}` stands on #{gem}: #{count(marked, 'line')} of #{count(files.size, 'file')}#{', which the conformance does not load' if (files.keys & contract.unloaded).any?}"
        end
      end
      contract.derived.each { lines << "- Reads from the locked code on each run: #{_1}" }
      lines << "- Conformance: #{folder.conformance ? "runs on #{RUNS_ON.fetch(contract.conformance_gems)}" : 'none'}"
      contract.questions.each_key { lines << "- Asks the application: `#{_1}`" }
      contract.assumptions.each { lines << "- Takes for true: #{_1}" }
      lines << "- Lean model: #{folder.model ? "[#{File.basename(folder.model)}](#{path}/#{File.basename(folder.model)})" : 'none'}"
      contract.certified_with.each { lines << "- Its certificate also uses the model of: `#{_1}`" }
      lines
    end

    def self.count(number, noun) = "#{number} #{noun}#{'s' unless number == 1}"
  end
end

# frozen_string_literal: true

# What each contract changes in the checker's answer on one run: the
# measure of the signatures before the contract against the measure after
# it, at the contract's place, on the files as the checker reads them
# there. The pipeline keeps the texts only when SIGFACTORY_CONTRACT_IMPACT
# is set (Contracts::Stages.impact?), and asks here once, at its end.
#
# A contract of a place with sheets is measured on the chain's signatures
# without it and with it, since its members reach the text only when the
# chain writes the sheets. A contract that names saved readers
# (`page.when_saved`) is measured on the split of the errors in two
# groups (saved_world.rb), with its readers and without them.
#
# Boundary: this file measures and counts. It knows no contract, and it
# changes nothing the pipeline writes but each contract's `impact.json`.

require "json"
require_relative "saved_world"

module Pipeline
  module Impact
    # The measure the pipeline gives one text on some files: a Hash with
    # :distinct_untyped and :diagnostics, as Chain.measure gives it.
    # `measure` is called with the text and the files, or nil for the
    # files of the pipeline's last stage.
    #
    # `saved` is the text the saved world starts from, the readers of the
    # run and the diagnostics of that text: the measure of a contract that
    # named readers is the second group with and without them.
    def self.measure(stages, output, saved:, &measure)
      cache = {}
      measured = ->(text, files) { cache[[text, files]] ||= measure.(text, files) }
      rows = stages.impact.to_h do |name, kept|
        row = { place: kept.fetch(:place) }
        unless kept.fetch(:before) == kept.fetch(:after) && kept.fetch(:files_before).equal?(kept.fetch(:files_after))
          before = measured.(kept.fetch(:before), kept.fetch(:files_before))
          after = measured.(kept.fetch(:after), kept.fetch(:files_after))
          row.merge!(compare(before, after))
          row[:lines] = added_lines(kept.fetch(:before), kept.fetch(:after))
        end
        readers = saved.fetch(:readers).select { _1[:contract] == name }
        row[:saved] = split(saved, readers, &measured) unless readers.empty?
        File.write(File.join(output, "contracts", name, "impact.json"), JSON.pretty_generate(row))
        [name, row]
      end
      rows
    end

    # The calls that lost their type or got it, and the errors that went
    # away or appeared, each told apart by its place, its code and its
    # message.
    def self.compare(before, after)
      key = ->(row) { row.values_at(:path, :line, :column, :id, :message) }
      untyped = ->(measure) { measure.fetch(:diagnostics).select { _1[:id] == "Sigfactory::UntypedCall" }.map(&key).uniq }
      errors = ->(measure) { measure.fetch(:diagnostics).select { _1[:severity].to_s == "error" }.map(&key).uniq }
      { untyped: { before: untyped.(before).size, after: untyped.(after).size, typed: (untyped.(before) - untyped.(after)).size,
                   lost: (untyped.(after) - untyped.(before)).size },
        errors: { before: errors.(before).size, after: errors.(after).size, gone: (errors.(before) - errors.(after)).size,
                  appeared: (errors.(after) - errors.(before)).size,
                  gone_at: (errors.(before) - errors.(after)).map { "#{_1[0]}:#{_1[1]} #{_1[3]}" },
                  appeared_at: (errors.(after) - errors.(before)).map { "#{_1[0]}:#{_1[1]} #{_1[3]}" } } }
    end

    # How many lines of signatures the contract's text has that the text
    # before it lacks, counted as a multiset: a contract that writes a
    # line a second time adds it.
    def self.added_lines(before, after)
      left = before.lines.tally
      after.lines.count { |line| left[line].to_i.positive? ? (left[line] -= 1) && false : true }
    end

    # The errors of the second group (only a kept nil gives them) with the
    # contract's readers and without them.
    def self.split(saved, readers, &measured)
      second = lambda do |chosen|
        world = SavedWorld.of(saved.fetch(:text), chosen)
        next 0 if world.written.empty?
        SavedWorld.groups(saved.fetch(:diagnostics), measured.(world.text, nil).fetch(:diagnostics)).fetch(:second).size
      end
      all = saved.fetch(:readers)
      { readers: readers.size, second: second.(all), second_without: second.(all - readers) }
    end
  end
end

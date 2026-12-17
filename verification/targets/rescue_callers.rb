# frozen_string_literal: true

# Resume the ordinary rounds after rescue exits settle. Only a direct
# chain back to a proven exit can add a result here.
require "tmpdir"

module OwnResults
  module RescueCallers
    module_function

    def target(file, node, type)
      at = node.location
      matches = file.fetch("calls", []).select do |call|
        call["method_name"] == node.name.to_s &&
          call.fetch("start").values_at("line", "column") == [at.start_line, at.start_character_column] &&
          call.fetch("end").values_at("line", "column") == [at.end_line, at.end_character_column]
      end
      return unless matches.one?

      call = matches.first
      return if call["built"] || call["kind"] != "typed" || call["return_type"] != type

      call["method_decls"].first if call["method_decls"]&.one?
    end

    def settle(app, work, source, results, ivars, proofs, trial, destination, runner: OwnResults)
      initial = results.dup
      variables = ivars.dup
      links = {}
      available = proofs.keys.to_set
      files = trial.fetch("files").to_h { [_1.fetch("path"), _1] }
      ROUNDS.times do |index|
        previous = results.dup
        wrote, = runner.round(app, work, source, results, ivars, "rescue-#{index + 1}")
        warn "rescue_callers round=#{index + 1} wrote=#{wrote}" if ENV["SIGFACTORY_RESCUE_CALLERS"] == "1"
        return unless variables == ivars && previous <= results

        if wrote.zero?
          return trial if results == initial

          output = "#{work}/calls-rescued-final.json"
          document = runner.scarp(app, output, calls: true)
          reader = RescueExits.new(app, document)
          return unless reader.diagnostics == RescueExits.new(app, trial).diagnostics
          return unless proofs.all? { |key, value| reader.proof(source.defs.fetch(key).path, source.rescues.fetch(key)) == value }

          checked = document.fetch("files").to_h { [_1.fetch("path"), _1] }
          links.each do |key, callee|
            file = checked.fetch(source.defs.fetch(key).path)
            return unless target(file, source.tails.fetch(key), results.fetch(key).last) == callee
          end
          FileUtils.mv(output, destination)
          return document
        end

        added = results.keys - previous.keys
        added.each do |key|
          facts = source.defs.fetch(key)
          node = source.tails[key]
          return unless node && facts.returns.zero?

          # A later caller may have an untyped answer in the first
          # normal check. Its declaration must already name this callee.
          file = files.fetch(facts.path)
          type = results.fetch(key).last
          callee = target(file, node, type) || target(file, node, "untyped")
          return unless available.include?(callee) && previous.fetch(callee).last == type

          links[key] = callee
        end
        available.merge(added)
      end
      raise "Rescue callers did not settle in #{ROUNDS} rounds"
    end
  end
end

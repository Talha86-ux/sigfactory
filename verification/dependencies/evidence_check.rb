# frozen_string_literal: true

# Reads the folder of run evidence that the replays of one pipeline left
# (run_evidence.rb) and fails when any replay stood on a method that the
# reviewed list does not cover: one that another definition displaced, or
# one that ran with a body that is not on the list. Only the methods the
# markers hit on the app's lock count (SIGFACTORY_REACHED). A contract read from
# such a method does not hold in that process, so the run must stop; the
# lines it prints name the method and what displaced it, for a person to
# read against the method's claim.
#
#   ruby verification/dependencies/evidence_check.rb FOLDER [--json]
#
# --json prints the sums for the daily metrics and does not fail.
require "json"

module EvidenceCheck
  STATES = %w[active displaced unreached unlisted inactive absent unsettled].freeze

  def self.read(folder)
    Dir[File.join(folder, "*.json")].sort.to_h { [File.basename(_1, ".json"), JSON.parse(File.read(_1))] }
  end

  # The states summed over the replays, the largest closure, and each
  # finding that stops the run, as "replay: method: why".
  def self.summary(runs)
    states = STATES.to_h { [_1, 0] }
    stops = []
    runs.each do |name, facts|
      # Judged against the whole list, a run stops on names that no
      # contract reads on this lock; the pipeline must pass the reached file.
      judged = facts.dig("definitions", "judged")
      stops << "#{name}: judged #{judged.inspect}, not \"reached\": SIGFACTORY_REACHED was not set" unless judged == "reached"
      facts.dig("definitions", "states").each { |state, count| states[state] = states.fetch(state, 0) + count }
      facts.dig("definitions", "displaced").each { |key, detail| stops << "#{name}: #{key}: #{detail}" }
      facts.dig("closure", "ran_unlisted").each { |key| stops << "#{name}: #{key}: ran with a body that is not on the list" }
    end
    largest = runs.max_by { _2.dig("closure", "methods") }
    { "replays" => runs.size, "states" => states,
      "largest_closure" => largest ? { "replay" => largest.first, "methods" => largest.last.dig("closure", "methods") } : nil,
      "stops" => stops }
  end
end

if $PROGRAM_NAME == __FILE__
  folder = ARGV.fetch(0)
  summary = EvidenceCheck.summary(EvidenceCheck.read(folder))
  if ARGV.include?("--json")
    puts JSON.generate(summary)
    exit
  end
  states = summary["states"].map { "#{_1} #{_2}" }.join(", ")
  puts "run evidence: #{summary['replays']} replays; #{states}"
  abort "no run evidence in #{folder}" if summary["replays"].zero?
  unless summary["stops"].empty?
    summary["stops"].each { warn "premise stopped: #{_1}" }
    abort "#{summary['stops'].size} methods the replays stood on are not covered by the reviewed list"
  end
end

# frozen_string_literal: true

# Reads the folder of run evidence that the conformances of one pipeline left
# (run_evidence.rb) and fails when a conformance stood on a method that nothing
# covers. Only the methods the markers hit on the app's lock count
# (SIGFACTORY_REACHED).
#
# A method is covered when its body is on the reviewed list. It is also
# covered when a lookup left a question for it (the file that
# SIGFACTORY_OBSERVED names, see method_digests.rb) and the answer is yes:
# for each contract that reads the method, one of the conformances the contract
# names ran it, with the body the lookup read in the archive. Such a
# method stands on the conformance alone, and the summary lists it as observed.
#
# The run stops on:
# - a method that another definition displaced;
# - a method that ran with two bodies in two processes of one conformance (a
#   conformance and the children it started, run_evidence.rb);
# - a method that ran with a body that is not on the list, with no
#   question for that body. The body is not the archive's, or no contract
#   that names a conformance reads it;
# - a question with the answer no: nobody read the body, and no conformance the
#   contract names ran it. Read the body (method_review.rb diff), or make
#   the conformance reach the method.
#
#   ruby verification/dependencies/evidence_check.rb FOLDER [--json]
#
# The questions are FOLDER/questions.jsonl when the file is there.
# --json prints the sums for the daily metrics and does not fail.
require "json"
require_relative "tree_digest"

module EvidenceCheck
  STATES = %w[active displaced unreached unlisted inactive absent unsettled].freeze
  QUESTIONS = "questions.jsonl"

  def self.read(folder)
    Dir[File.join(folder, "*.json")].sort.to_h { [File.basename(_1, ".json"), JSON.parse(File.read(_1))] }
  end

  # { conformance => { method => body digest } } of the methods that ran.
  def self.closures(folder)
    Dir[File.join(folder, "*.closure")].sort.to_h do |file|
      [File.basename(file, ".closure"), File.foreach(file, chomp: true).to_h { _1.rpartition(" ").values_at(0, 2) }]
    end
  end

  # { [method, body digest] => { contract => conformances } }. Several lookups
  # can ask about one body.
  def self.questions(folder)
    file = File.join(folder, QUESTIONS)
    return {} unless File.exist?(file)
    File.foreach(file).map { JSON.parse(_1) }.group_by { [_1.fetch("key"), _1.fetch("digest")] }.transform_values do |lines|
      lines.map { _1.fetch("observers") }.reduce { |all, one| all.merge(one) { |_, a, b| a | b } }
    end
  end

  # The states summed over the conformances, the largest closure, each method
  # that stands on a conformance alone, and each finding that stops the run, as
  # "conformance: method: why".
  def self.summary(runs, closures: {}, questions: {})
    states = STATES.to_h { [_1, 0] }
    stops = []
    runs.each do |name, facts|
      # Judged against the whole list, a run stops on names that no
      # contract reads on this lock; the pipeline must pass the reached file.
      judged = facts.dig("definitions", "judged")
      stops << "#{name}: judged #{judged.inspect}, not \"reached\": SIGFACTORY_REACHED was not set" unless judged == "reached"
      facts.dig("definitions", "states").each { |state, count| states[state] = states.fetch(state, 0) + count }
      facts.dig("definitions", "displaced").each { |key, detail| stops << "#{name}: #{key}: #{detail}" }
      # Digests of another form never equal the list's, so each would read as
      # a body nobody read; one line says why instead.
      form = facts.dig("closure", "form")
      next stops << "#{name}: digested in the form #{form || 'of tokens'}, not #{TreeDigest.form_name}" unless form == TreeDigest.form_name
      Array(facts.dig("closure", "two_bodies")).each { stops << "#{name}: #{_1}: ran with two bodies in the conformance's processes" }
      facts.dig("closure", "ran_unlisted").each do |key|
        next if questions.key?([key, closures.dig(name, key)])
        stops << "#{name}: #{key}: ran with a body that is not on the list"
      end
    end
    observed = []
    questions.sort.each do |(key, digest), observers|
      ran = observers.transform_values { |conformances| conformances.select { closures.dig(_1, key) == digest } }
      ran.each do |contract, conformances|
        next unless conformances.empty?
        stops << "#{contract}: #{key}: nobody read the body #{digest[0, 12]}, and #{observers.fetch(contract).join(', ')} did not run it"
      end
      observed << { "key" => key, "digest" => digest, "observers" => ran } if ran.values.none?(&:empty?)
    end
    largest = runs.max_by { _2.dig("closure", "methods") }
    { "conformances" => runs.size, "reused" => runs.count { _2.key?("reused_from") }, "states" => states,
      "largest_closure" => largest ? { "conformance" => largest.first, "methods" => largest.last.dig("closure", "methods") } : nil,
      "observed" => observed, "stops" => stops }
  end

  def self.of(folder) = summary(read(folder), closures: closures(folder), questions: questions(folder))
end

if $PROGRAM_NAME == __FILE__
  folder = ARGV.fetch(0)
  summary = EvidenceCheck.of(folder)
  if ARGV.include?("--json")
    puts JSON.generate(summary)
    exit
  end
  states = summary["states"].map { "#{_1} #{_2}" }.join(", ")
  reused = summary["reused"].zero? ? "" : " (#{summary['reused']} kept from an earlier run, conformance_cache.rb)"
  puts "run evidence: #{summary['conformances']} conformances#{reused}; #{states}"
  abort "no run evidence in #{folder}" if summary["conformances"].zero?
  summary["observed"].each do |method|
    by = method["observers"].map { |contract, conformances| "#{contract} by #{conformances.join(', ')}" }.join("; ")
    puts "observed: #{method['key']} (#{method['digest'][0, 12]}) stands on a conformance alone: #{by}"
  end
  unless summary["stops"].empty?
    summary["stops"].each { warn "premise stopped: #{_1}" }
    abort "#{summary['stops'].size} methods the conformances stood on are not covered"
  end
end

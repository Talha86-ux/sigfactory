# frozen_string_literal: true

# Join a rename comparison to the gem's decisions and the checker's writes.
# Read the same settled copy that supplied the signatures. Never boot the app
# or treat a missing write or decision as evidence that a read is safe.
require "set"
require_relative "renamable"

module ControllerVariables
  def self.key(owner, name)
    [owner.delete_prefix("::"), name]
  end

  # One method may read the same variable more than once. Count it once
  # for that variable, even when another blocker would still stop a rename.
  def self.rank(answers, controllers)
    names = controllers.map { _1.name.delete_prefix("::") }.to_set
    methods = Hash.new { |h, k| h[k] = Set.new }
    answers.each do |answer|
      next unless answer.renamable == false

      answer.causes.each_value do |cause|
        match = /\Ainstance variable (@\w+) of (\S+)\z/.match(cause) or next
        owner, name = key(match[2], match[1])
        methods[[owner, name]] << answer.target if names.include?(owner)
      end
    end
    methods.sort_by { |pair, targets| [-targets.size, *pair] }.first(15)
  end

  def self.report(ranked, decisions, assignments, reads)
    results = decisions.to_h { |row| [key(row.fetch("owner"), row.fetch("name")), row] }
    writes = assignments.reject { _1.owner.nil? }.group_by { key(_1.owner, _1.name) }
    verdicts = reads.to_h { [key(_1.owner, _1.name), _1] }
    ranked.map do |pair, targets|
      read = verdicts[pair]
      { owner: pair.first, name: pair.last, blocked: targets.size, methods: targets.sort,
        decision: results[pair], writes: writes.fetch(pair, []).map(&:to_h),
        unsettled_read: read && !read.settled? ? read.to_h : nil }
    end
  end

  # A checker with a broken signature can write a calls file with no
  # calls. That does not mean that no variable blocked a rename.
  def self.check_calls(files)
    ruby = files.select { _1["kind"] == "ruby" }
    raise "No Ruby files in the calls document" if ruby.empty?

    missing = ruby.reject { _1["calls"].is_a?(Array) }
    raise "Missing calls for #{missing.first.fetch('path')}" unless missing.empty?
  end

  def self.run(app, run_folder, output)
    facts = Sigfactory::Workspace.new(app).facts
    abort "Expected facts with types from bodies enabled" unless facts&.types_from_bodies
    decisions = JSON.parse(File.read(File.join(app, ".sigfactory/results.json"))).fetch("variables")
    check_calls(JSON.parse(File.read(File.join(output, "calls.json"))).fetch("files"))
    methods = JSON.parse(File.read(File.join(output, "methods.json")))
    answers = Renamable.read_answers(run_folder, output)
    abort "Rename answers do not cover the requested methods" unless !answers.empty? &&
      answers.map(&:target).sort == methods.map { _1.fetch("target") }.sort
    abort "Incomplete rename answers" if answers.any? { _1.renamable.nil? }

    project = Sigfactory::Project.open(app)
    project.reading(facts.libraries&.loaded || [])
    files = project.checked_files.select { _1.end_with?(".rb") }
    texts = files.to_h { [_1, File.read(File.join(app, _1), encoding: "UTF-8")] }
    reads = Sigfactory::Assigned.variables(texts, facts.controllers)
    report(rank(answers, facts.controllers), decisions, project.answering_results.assignments(files), reads)
  end
end

if $PROGRAM_NAME == __FILE__
  require_relative "../../lib/sigfactory"
  abort "Expected the settled app, the rename run and its answers" unless ARGV.size == 3
  puts JSON.pretty_generate(ControllerVariables.run(*ARGV.map { File.expand_path(_1) }))
end

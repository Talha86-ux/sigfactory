# frozen_string_literal: true

# Keep every diagnostic for grading in the job artifact, and for the
# check KPI (numbers.rb, with the ledger of ledger.rb). It turns both
# switches on in the copy, so run it last: the other measurements never
# read these types.
#
#   ruby verification/targets/full_check.rb <app> <revision> <output> [--tests]
#
# With --tests it turns check_tests on too and keeps only the places in
# test/ and spec/, for the tests' own KPI: their lines are not graded yet,
# so they stay out of the app's count.
require "json"
require "open3"
require_relative "check_counts"

module FullCheck
  SWITCHES = %w[types_from_bodies check_templates].freeze
  TESTS = %r{\A(test|spec)/}

  def self.run(app, revision, output, tests: false)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    switches = tests ? [*SWITCHES, "check_tests"] : SWITCHES
    config = File.join(app, "config/sigfactory.rb")
    File.open(config, "a") { |file| file.puts "", *switches.map { "Sigfactory.#{_1} = true" } }
    env = { "SIGFACTORY_CHECKER" => "scarp", "BUNDLE_GEMFILE" => nil }
    system(env, "bundle", "exec", "sigfactory", "facts", chdir: app, out: File::NULL, exception: true)
    facts = JSON.parse(File.read(File.join(app, ".sigfactory/facts.json")))
    settings = facts.slice(*switches)
    raise "Expected every switch on" unless settings.size == switches.size && settings.values.all?(true)

    system(env, "bundle", "exec", "sigfactory", "rbs", chdir: app, out: File::NULL, exception: true)
    text, status = Open3.capture2(env, "bundle", "exec", "sigfactory", "check", "--json", "--no-baseline", "--frozen", chdir: app)
    rows = text.lines.map { JSON.parse(_1) }
    raise "Incomplete check" unless status.exitstatus == (rows.empty? ? 0 : 1)

    rows.each { |row| %w[path line column id message].each { row.fetch(_1) } }
    rows = in_tests(rows) if tests
    seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round
    report = settings.merge("checker" => "scarp", "target_commit" => revision, "seconds" => seconds, "check" => CheckCounts.count(rows), "diagnostics" => rows)
    File.write(output, JSON.generate(report) + "\n")
    # Keep the evidence even when the next step cannot use the result.
    raise "No checked diagnostics" if CheckCounts.stopped?(rows)
  end

  # The places in test/ and spec/. A place folded into a first read
  # outside them becomes the first read of its own group, so each group
  # the tests keep still has one.
  def self.in_tests(rows)
    kept = rows.select { TESTS.match?(_1.fetch("path")) }
    ids = kept.filter_map { _1["finding_id"] }
    kept.map do |row|
      first = row["folded_into"]
      next row if first.nil? || ids.include?(first)

      ids << first
      row.except("folded_into").merge("finding_id" => first)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  tests = !args.delete("--tests").nil?
  abort "usage: full_check.rb <app> <revision> <output> [--tests]" unless args.size == 3
  FullCheck.run(*args, tests:)
end

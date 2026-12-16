# frozen_string_literal: true

# Keep every diagnostic for grading in the job artifact, and for the
# check KPI (numbers.rb, with the ledger of ledger.rb). It turns both
# switches on in the copy, so run it last: the other measurements never
# read these types.
require "json"
require "open3"
require_relative "check_counts"

module FullCheck
  def self.run(app, revision, output)
    config = File.join(app, "config/sigfactory.rb")
    File.open(config, "a") { _1.puts "\nSigfactory.types_from_bodies = true\nSigfactory.check_templates = true" }
    env = { "SIGFACTORY_CHECKER" => "scarp", "BUNDLE_GEMFILE" => nil }
    system(env, "bundle", "exec", "sigfactory", "facts", chdir: app, out: File::NULL, exception: true)
    facts = JSON.parse(File.read(File.join(app, ".sigfactory/facts.json")))
    settings = facts.slice("types_from_bodies", "check_templates")
    raise "Expected both switches on" unless settings.size == 2 && settings.values.all?(true)

    system(env, "bundle", "exec", "sigfactory", "rbs", chdir: app, out: File::NULL, exception: true)
    text, status = Open3.capture2(env, "bundle", "exec", "sigfactory", "check", "--json", "--no-baseline", "--frozen", chdir: app)
    rows = text.lines.map { JSON.parse(_1) }
    raise "Incomplete check" unless status.exitstatus == (rows.empty? ? 0 : 1)

    rows.each { |row| %w[path line column id message].each { row.fetch(_1) } }
    report = settings.merge("checker" => "scarp", "target_commit" => revision, "check" => CheckCounts.count(rows), "diagnostics" => rows)
    File.write(output, JSON.generate(report) + "\n")
  end
end

FullCheck.run(*ARGV) if $PROGRAM_NAME == __FILE__

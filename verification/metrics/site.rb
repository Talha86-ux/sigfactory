# frozen_string_literal: true

# Builds the Pages site from the history: the page, the history itself, and
# one shields.io endpoint file per badge, so the README holds fixed URLs and
# no number.
#
#   ruby verification/metrics/site.rb HISTORY.jsonl OUT_DIR
require "json"
require "fileutils"

history, out = ARGV
abort "Usage: ruby verification/metrics/site.rb HISTORY.jsonl OUT_DIR" unless history && out
lines = File.readlines(history, chomp: true).reject(&:empty?).map { JSON.parse(_1) }
FileUtils.mkdir_p(out)
FileUtils.cp(File.join(__dir__, "site", "index.html"), out)
FileUtils.cp(history, File.join(out, "history.jsonl"))

badge = ->(name, label, message) do
  File.write(File.join(out, "#{name}.json"),
    JSON.generate(schemaVersion: 1, label:, message:, color: message == "no run" ? "lightgrey" : "blue"))
end
# A share is written with its numerator and denominator, so a reader sees
# what it counts.
count = ->(n) { n.to_s.reverse.scan(/\d{1,3}/).join(",").reverse }
pct = ->(n, d) { "#{(100.0 * n / d).floor}% (#{count.(n)} / #{count.(d)})" }
# The badges follow the first target of docs/goals.md, the one the work is on.
first, title = "codetriage", "CodeTriage"
own = lines.select { _1.dig("target", "name") == first }
typed = own.reverse.find { _1["types"] }
features = own.reverse.find { _1["features"] }
lean = lines.last&.fetch("lean")
badge.("badge-types", "#{title} calls typed",
  typed ? pct.(typed["types"]["typed"], typed["types"]["all"]) : "no run")
# Each feature weighs as much as the target calls it, so the share follows
# the code that runs. A model checked on the shop only counts as modeled.
calls = features&.dig("features", "calls")
badge.("badge-features", "#{title} calls with a Lean model",
  calls ? "#{pct.(calls["shop"] + calls["target"], calls.values.sum)}, checked on #{title} #{pct.(calls["target"], calls.values.sum)}" : "no run")
badge.("badge-theorems", "Lean theorems", lean ? "#{lean["theorems"]}, sorry #{lean["sorry"]}" : "no run")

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
typed = lines.reverse.find { _1["types"] }
features = lines.reverse.find { _1["features"] }
lean = lines.last&.fetch("lean")
badge.("badge-types", "Writebook calls typed",
  typed ? "#{(100.0 * typed["types"]["typed"] / typed["types"]["all"]).floor}%" : "no run")
badge.("badge-features", "Rails features checked in Lean on Writebook",
  features ? "#{features["features"]["stages"]["target"]} of #{features["features"]["used"]}" : "no run")
badge.("badge-theorems", "Lean theorems", lean ? "#{lean["theorems"]}, sorry #{lean["sorry"]}" : "no run")

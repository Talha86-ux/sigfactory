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
# Each feature weighs as much as Writebook calls it, so the share follows the
# code that runs. A model checked on the shop only counts as modeled.
calls = features&.dig("features", "calls")
share = ->(n) { "#{(100.0 * n / calls.values.sum).floor}%" }
badge.("badge-features", "Writebook calls with a Lean model",
  calls ? "#{share.(calls["shop"] + calls["target"])}, checked on Writebook #{share.(calls["target"])}" : "no run")
badge.("badge-theorems", "Lean theorems", lean ? "#{lean["theorems"]}, sorry #{lean["sorry"]}" : "no run")

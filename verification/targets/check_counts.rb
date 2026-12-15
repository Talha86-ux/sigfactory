# frozen_string_literal: true

# Count the lines a person reads and the places tools can visit in the
# same check. Keep only the numbers, since messages may quote app code.
require "json"

module CheckCounts
  def self.count(rows)
    ids = rows.filter_map { _1["finding_id"] }
    links = rows.filter_map { _1["folded_into"] }
    raise "Missing first read" unless (links - ids).empty?

    { "places" => rows.size, "lines" => rows.size - links.size, "groups" => ids.size }
  end
end

if $PROGRAM_NAME == __FILE__
  file = ARGV.fetch(0)
  summary = JSON.parse(File.read(file))
  summary["check"] = CheckCounts.count($stdin.each_line.map { JSON.parse(_1) })
  File.write(file, JSON.pretty_generate(summary) + "\n")
end

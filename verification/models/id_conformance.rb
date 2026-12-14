# frozen_string_literal: true

# Compare the complete finite Lean corpus against both actual shop codecs.
# Keep conversion exceptions distinct from nil and from differing integers.
require "json"

module IdConformance
  def self.expected(lines)
    rows = lines.map do |line|
      text, cast, decoded = line.split
      { "text" => text, "cast" => Integer(cast, 10), "decoded" => decoded == "error" ? nil : Integer(decoded, 10) }
    end
    raise "Incomplete Lean corpus" unless rows.map { _1.fetch("text") } == (0..99).map { format("0%02d", _1) }
    rows
  end

  def self.compare(expected, rows)
    raise unless rows.map { _1.fetch("key") }.sort == %w[Customer::Id Order::Id]
    rows.each do |row|
      raise "Ruby disagrees for #{row['key']}" unless row.fetch("matrix") == expected
    end
    different = expected.select { _1["decoded"] && _1["cast"] != _1["decoded"] }
    { per_key: expected.size, rejected: expected.count { _1["decoded"].nil? },
      different: different.size, first_difference: different.first, keys: rows.map { _1["key"] } }
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  trace = JSON.parse(File.read("#{output}/id_trace.json"))
  report = IdConformance.compare(IdConformance.expected($stdin.each_line), trace.fetch("rows"))
  File.write("#{output}/id_conformance.json", JSON.pretty_generate(report))
  puts report.inspect
end

# frozen_string_literal: true

# Compare the gem's own checks before and after body inference. The run
# keeps counts. Only the job artifact gets the changed diagnostic rows.
require "json"

module CheckCounts
  # A clean check has no rows. A stopped check has no usable count.
  def self.stopped?(rows)
    !rows.empty? && rows.all? { _1["id"] == "Sigfactory::NotChecked" }
  end

  # Only compare stages the run requested. Optional stages may be absent.
  def self.incomplete(document)
    %w[full_check full_check_tests renamable renamable_tests].select do |stage|
      part = document[stage]
      part && part["status"] != 0
    end
  end

  def self.count(rows)
    ids = rows.filter_map { _1["finding_id"] }
    links = rows.filter_map { _1["folded_into"] }
    raise "Missing first read" unless (links - ids).empty?

    { "places" => rows.size, "lines" => rows.size - links.size, "groups" => ids.size }
  end

  def self.key(row) = %w[path id message].map { row.fetch(_1) }

  # As on the shelf, a moved line still matches. Spend each match once
  # so two identical errors becoming one leaves one removal to grade.
  def self.extra(rows, other)
    left = other.map { key(_1) }.tally
    rows.select do |row|
      k = key(row)
      left[k] = left.fetch(k, 0) - 1
      left[k].negative?
    end
  end

  def self.parameters(rows)
    missing = rows.reject { _1.fetch("type") }
    reasons = missing.map { _1.fetch("reason") || raise("Missing parameter reason") }.tally
    { "typed" => rows.size - missing.size, "untyped" => missing.size,
      "reasons" => reasons.sort_by { |reason, n| [-n, reason] }.first(10).to_h }
  end

  def self.read(path) = File.readlines(path).map { JSON.parse(_1) }

  def self.write(folder, before, after, results)
    path = File.join(folder, "summary.json")
    summary = JSON.parse(File.read(path))
    off = read(before)
    on = read(after)
    changes = { "removed" => extra(off, on), "added" => extra(on, off) }
    summary["check"] = count(on).merge("before" => count(off), **changes.transform_values(&:size))
    summary["parameters"] = parameters(JSON.parse(File.read(results)).fetch("parameters"))
    File.write(File.join(folder, "changes.json"), JSON.pretty_generate(changes) + "\n")
    File.write(path, JSON.pretty_generate(summary) + "\n")
  end
end

CheckCounts.write(*ARGV) if $PROGRAM_NAME == __FILE__

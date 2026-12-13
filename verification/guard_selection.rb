# frozen_string_literal: true

# Join lexical alternatives to direct public method observations. A
# branch is selected by identity and location, never by guessing a predicate.
module GuardSelection
  FIELDS = %w[gem path owner singleton name].freeze

  def self.key(row)
    row.values_at(*FIELDS)
  end

  def self.reason(row, methods, existing)
    return "overlaps ordinary inventory" if existing
    return "not observed public" if methods.empty?
    return "ambiguous observation" unless methods.one?
    live = methods.first
    return "inactive definition" unless live["active"]
    return "file changed" unless row.fetch("source_sha256") == live["source_sha256"]
    return "different definition line" unless row.fetch("line") == live["line"]
    return "ambiguous source location" unless row["unique_line"]
    return "parameters unresolved" unless row["parameters"]
    return "parameter mismatch" unless row["parameters"] == live["parameters"]
  end

  def self.audit(gems, written, observed)
    existing = written.to_h { [key(_1).last(3), true] }
    runtime = observed.group_by { key(_1) }
    rows = gems.flat_map do |gem|
      gem.fetch("guarded", []).map do |candidate|
        row = candidate.merge("gem" => gem.fetch("name"))
        k = key(row)
        row.merge("rejection" => reason(row, runtime.fetch(k, []), existing[k.last(3)]))
      end
    end
    selected = rows.reject { _1["rejection"] }
    raise "Duplicate active branch" unless selected.map { key(_1).last(3) }.uniq.size == selected.size
    per_gem = gems.to_h do |g|
      group = rows.select { _1["gem"] == g["name"] }
      [g["name"], { definitions: group.size, active: group.count { !_1["rejection"] } }]
    end
    summary = { definitions: rows.size, distinct_keys: rows.map { key(_1) }.uniq.size, active: selected.size,
                active_gems: selected.map { _1["gem"] }.uniq.size, parameters: selected.sum { _1["parameters"].size },
                inferred: selected.count { _1["evidence"] }, rejected: rows.filter_map { _1["rejection"] }.tally }
    { summary:, per_gem:, rows: }
  end
end

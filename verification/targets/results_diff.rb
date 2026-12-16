# frozen_string_literal: true

# Compares the decisions of the rounds of types from bodies that two
# checkers made on one app (each a `.sigfactory/results.json`): per method,
# per instance variable, and per parameter, the type, or the reason it
# stays untyped. Keep reasons visible even when the decisions agree.
#   ruby verification/targets/results_diff.rb <steep results.json> <scarp results.json> [--summary <file>]
# It prints each line that differs and exits 0; the counts go to the summary
# file, which the run keeps beside the times.
require "json"

module ResultsDiff
  KINDS = {
    "methods" => ->(row) { "#{row.fetch('owner')}#{row.fetch('singleton') ? '.' : '#'}#{row.fetch('name')}" },
    "variables" => ->(row) { "#{row.fetch('owner')} #{row.fetch('name')}" },
    "parameters" => ->(row) { "#{row.fetch('owner')}##{row.fetch('method')}(#{row.fetch('parameter')})" }
  }.freeze

  Decision = Data.define(:type, :reason) do
    def to_s = type || "untyped (#{reason})"
  end

  # Each kind's decisions by the name they are about. A name twice in one
  # document is a fault of the document, not a difference.
  def self.index(document, kind)
    rows = document.fetch(kind)
    named = rows.to_h { [KINDS.fetch(kind).call(_1), Decision.new(_1["type"], _1["type"] ? nil : _1["reason"])] }
    raise "#{kind}: a name is decided twice" unless named.size == rows.size

    named
  end

  # Every difference, as [kind, name, steep's value or nil, scarp's or nil].
  def self.differences(steep, scarp)
    KINDS.keys.flat_map do |kind|
      left = index(steep, kind)
      right = index(scarp, kind)
      (left.keys | right.keys).sort.filter_map do |name|
        [kind, name, left[name], right[name]] unless left[name] == right[name]
      end
    end
  end

  def self.reason_only?(left, right)
    left && right && left.type.nil? && right.type.nil?
  end

  def self.line(kind, name, steep, scarp)
    return "only steep #{kind} #{name}: #{steep}" if scarp.nil?
    return "only scarp #{kind} #{name}: #{scarp}" if steep.nil?

    label = reason_only?(steep, scarp) ? "reason" : "differs"
    "#{label} #{kind} #{name}: steep #{steep} / scarp #{scarp}"
  end

  def self.summary(steep, scarp, found)
    counts = KINDS.keys.to_h do |kind|
      mine = found.select { _1.first == kind }
      [kind, {
        "steep" => steep.fetch(kind).size, "scarp" => scarp.fetch(kind).size,
        "differs" => mine.count { _1[2] && _1[3] && !reason_only?(_1[2], _1[3]) },
        "reasons" => mine.count { reason_only?(_1[2], _1[3]) }, "only_steep" => mine.count { _1[3].nil? }, "only_scarp" => mine.count { _1[2].nil? }
      }]
    end
    { "same" => found.all? { reason_only?(_1[2], _1[3]) }, "counts" => counts }
  end

  def self.main(argv)
    steep_path, scarp_path, flag, out = argv
    raise ArgumentError, "usage: results_diff.rb <steep> <scarp> [--summary <file>]" unless steep_path && scarp_path && (flag.nil? || (flag == "--summary" && out))

    steep = JSON.parse(File.read(steep_path))
    scarp = JSON.parse(File.read(scarp_path))
    found = differences(steep, scarp)
    found.each { puts line(*_1) }
    File.write(out, "#{JSON.pretty_generate(summary(steep, scarp, found))}\n") if out
    0
  end
end

exit ResultsDiff.main(ARGV) if $PROGRAM_NAME == __FILE__

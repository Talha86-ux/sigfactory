# frozen_string_literal: true

# Compare eligibility decisions for every branch, including rejections.
# Reconstruct the observation groups and ordinary keys from the two inputs.
require "json"
require "digest"

module GuardCertificates
  def self.nat(n)
    raise unless n.is_a?(Integer) && n >= 0
    n
  end

  def self.stamp(row, ids)
    digest = row.fetch("source_sha256")
    params = row.fetch("parameters")
    d = ids[digest] ||= ids.size
    p = ids[params] ||= ids.size
    "⟨#{d}, #{nat(row.fetch('line'))}, #{p}⟩"
  end

  def self.render(inventory, runtime)
    owners = {}
    names = %w[owner singleton name]
    inventory.fetch("gems").each do |gem|
      gem.fetch("methods").each { |m| owners[m.values_at(*names)] = true }
    end
    fields = %w[gem path owner singleton name]
    groups = runtime.fetch("observed").group_by { _1.values_at(*fields) }
    ids = {}
    cases = runtime.fetch("guarded").fetch("rows").map.with_index do |row, i|
      fresh = !owners[row.values_at(*names)]
      unique = row.fetch("unique_line") == true
      written = row["parameters"] ? "(some #{stamp(row, ids)})" : "none"
      live = groups.fetch(row.values_at(*fields), []).map do |method|
        "⟨#{method.fetch('active') == true}, #{stamp(method, ids)}⟩"
      end
      args = "#{fresh} #{unique} #{written} [#{live.join(', ')}]"
      if row.fetch("rejection")
        "theorem skip_#{i} : ¬ eligible #{args} := fun h => (by decide : selectBranch #{args} ≠ true) ((correct _ _ _ _).mpr h)"
      else
        "theorem take_#{i} : eligible #{args} := (correct _ _ _ _).mp (by decide)"
      end
    end
    raise "Missing cases" unless cases.size == inventory.fetch("gems").sum { _1.fetch("guarded").size }
    ["import Guard", "open Sigfactory.Guard", *cases].join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  runtime = JSON.parse(File.read("#{root}/runtime.json"))
  bytes = File.binread("#{root}/source.json")
  raise unless runtime.fetch("inventory_sha256") == Digest::SHA256.hexdigest(bytes)
  File.write("#{root}/GuardChecks.lean", GuardCertificates.render(JSON.parse(bytes), runtime))
end

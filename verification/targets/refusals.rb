# frozen_string_literal: true

# Counts each refused method once, in the order a better type or a wider
# search could help. The second denominator looks at every reason because
# a method can have both an unknown receiver and a fixed name.
# This reads tydy's verdicts and never changes one.
module Refusals
  ORDER = %w[no_type unchecked interface fixed other].freeze
  INTERFACE = /goes through the interface ([^,]+),/

  def self.kind(reason)
    case reason
    when /the receiver is untyped|could not resolve the call/ then "no_type"
    when /a template names |file the type checker did not read/ then "unchecked"
    when INTERFACE then "interface"
    when /constructor called through|declared by a library|looks up .* by name|names the method by a literal|calls the method by name|alias names the method|observes the method name/
      "fixed"
    else "other"
    end
  end

  # A route may be reported as an assumption even for a successful rename.
  # A bare spelling alone does not tell us that another program calls it.
  def self.fixed?(answer)
    answer.blockers.any? { kind(_1.fetch("reason")) == "fixed" } ||
      answer.assumptions.any? { _1.fetch("reason").include?("which a router calls by name") }
  end

  def self.count(methods, allowed = [])
    groups = ORDER.to_h { [_1, 0] }
    folders = []
    interfaces = []
    fixed = allowed.count { fixed?(_1) }
    templates = 0
    methods.each do |answer|
      rows = answer.blockers
      kinds = rows.map { kind(_1.fetch("reason")) }
      groups[ORDER.find { kinds.include?(_1) } || "other"] += 1
      fixed += 1 if fixed?(answer)
      templates += rows.count { _1["reason"].start_with?("a template names ") }
      folders.concat(rows.filter_map do |row|
        next unless kind(row["reason"]) == "unchecked"
        path = row.fetch("path")
        File.dirname(path).split("/").first(2).join("/")
      end.uniq)
      interfaces.concat(rows.filter_map { _1["reason"][INTERFACE, 1]&.split(/[#.]/, 2)&.first }.uniq)
    end
    { "groups" => groups, "fixed_names" => fixed, "free_renamable" => allowed.count { !fixed?(_1) }, "template_lines" => templates,
      "unchecked_folders" => folders.tally, "interfaces" => interfaces.tally.sort_by { [-_2, _1] }.first(5).to_h }
  end
end

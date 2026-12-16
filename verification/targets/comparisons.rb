# frozen_string_literal: true

# Join the settings of one run by target. Only counts and locations go
# into the run document. Source text stays in the pinned checkout.
require "json"
require "set"
require_relative "refusals"

module Comparisons
  def self.rows(folder)
    File.foreach(File.join(folder, "blockers.jsonl")).lazy.map { JSON.parse(_1) }
  end

  # A line can hold several calls. These matches are candidates for a
  # reader to check, never proof that a particular call changed type.
  def self.matches(off, on)
    lost = rows(off).filter_map { |name, path, line, reason| [name, path, line] if reason.start_with?("the receiver is untyped") }.to_set
    rows(on).filter_map do |name, path, line, reason|
      interface = reason[Refusals::INTERFACE, 1]
      [path, line, interface] if interface && lost.include?([name, path, line])
    end.uniq.first(30)
  end

  def self.collect(root, target)
    counts = {}
    %w[shipped bare].each do |contracts|
      off, on = %w[off on].map do |switch|
        mode = "#{contracts}-#{switch}"
        folder = File.join(root, "comparison-#{target}-#{mode}")
        summary = File.join(folder, "summary.json")
        next unless File.file?(summary)

        counts[mode] = JSON.parse(File.read(summary))
        variables = File.join(folder, "controller_variables.json")
        counts[mode]["controller_variables"] = JSON.parse(File.read(variables)) if File.file?(variables)
        folder
      end
      counts["#{contracts}-on"]["interface_matches"] = matches(off, on) if off && on
    end
    %w[templates templates-on].each do |mode|
      summary = File.join(root, "comparison-#{target}-#{mode}", "summary.json")
      counts[mode] = JSON.parse(File.read(summary)) if File.file?(summary)
    end
    counts
  end
end

if $PROGRAM_NAME == __FILE__
  root, *files = ARGV
  files.each do |file|
    document = JSON.parse(File.read(file))
    document["comparison"] = Comparisons.collect(root, File.basename(file, ".json"))
    File.write(file, JSON.pretty_generate(document) + "\n")
  end
end

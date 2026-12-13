# frozen_string_literal: true

# Independently encode the whole observed owner set. Restrict method
# lists to queried names only, retaining owners with no such methods.
require "json"

module ReceiverCertificates
  def self.render(inventory, bindings)
    lines = ["import Receivers", "open Sigfactory.Receivers"]
    owners = inventory.keys.each_with_index.to_h
    bindings.each_value do |group|
      group.each_value do |binding|
        names = binding.fetch("calls").map { _1.fetch("name") }.uniq
        raise if names.empty?
        table = inventory.map do |name, facts|
          ids = names.each_index.select { facts.fetch("methods").include?(names[_1]) }
          "(#{owners.fetch(name)}, #{ids})"
        end
        candidates = binding.fetch("candidates").map { owners.fetch(_1) }
        lines << "theorem receiver_#{lines.size} : selectOwners [#{table.join(', ')}] #{names.each_index.to_a} = #{candidates} := by decide"
      end
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  inventory = JSON.parse(File.read("#{root}/consumer_trace.json")).fetch("inventory")
  groups = JSON.parse(File.read("#{root}/consumers.json")).fetch("bindings")
  raise unless groups.values.sum(&:size) == 6
  File.write("#{root}/ReceiverChecks.lean", ReceiverCertificates.render(inventory, groups))
end

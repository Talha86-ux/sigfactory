# frozen_string_literal: true

# What the contracts about controllers and requests share: the read of a
# locked gem's files by marker lines, and the controllers of an
# application with their ancestry. The contract of strong parameters
# itself is contracts/gems/actionpack/strong_parameters.
#
# Boundary: this file reads archives and source text. It writes no
# signature.

require_relative "../models/portable_schema"
require_relative "../dependencies/inventory"
require_relative "../dependencies/method_digests"

module PortableParameters
  # The evidence of each named file of the lock's gems, or nil when a gem,
  # a file, or a marker is missing, or a method the markers sit in may
  # not stand. A block gets each path and source and gives what the
  # caller adds to that file's evidence, or nil to stop.
  #
  # `partial` names the paths whose markers are each a part of a line,
  # where the rest of the line is not what the contract reads.
  def self.sources(lock, cache, files:, partial: [], &extra)
    packages = Inventory.packages(lock, cache)
    evidence = {}
    files.each do |name, paths|
      gem = packages.find { _1[:name] == name }
      return unless gem && gem[:sha256]
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
        markers = paths[path] or next
        source = entry.read
        evidence[path] = source_evidence(path, source, markers, gem[:id], part: partial.include?(path), &extra)
      end
      return unless paths.keys.all? { evidence[_1] }
    end
    evidence
  end

  def self.source_evidence(path, source, markers, gem, part: false)
    # A marker is one line, or the lines one Rails version or another writes.
    found = markers.map { |marker| Array(marker).filter_map { MethodDigests.find(source, _1, part:) }.first }
    return if found.include?(nil)
    added = block_given? ? yield(path, source) : {}
    return unless added
    return unless MethodDigests.reviewed?(gem, path, source, markers, found.map(&:succ))
    { gem:, sha256: Digest::SHA256.hexdigest(source), lines: found.map(&:succ) }.merge(added)
  end

  BASES = %w[ActionController::Base ActionController::API].freeze

  def self.controllers(files)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") }, true)
    rows = {}
    loop do
      base = rows.size
      groups.each do |name, entries|
        next unless entries.one? && !rows.key?(name)
        path, node = entries.first
        parent = node.superclass&.slice&.delete_prefix("::")
        next unless BASES.include?(parent) || rows.key?(parent)
        rows[name] = { owner: name, parent:, path:, line: node.location.start_line }
      end
      break if rows.size == base
    end
    rows.values
  end
end

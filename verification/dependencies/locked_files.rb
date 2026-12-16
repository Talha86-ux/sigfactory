# frozen_string_literal: true

# The evidence of the files of a lock's gems that a contract stands on:
# each file read from its archive in the cache, found by its marker lines,
# and kept only when the methods the markers sit in may stand. A contract's
# `stands_on` reads its files through here, and so do the stages that
# have not moved into a contract yet.
#
# Boundary: this file reads archives and source text. It writes no
# signature.

require "digest"
require_relative "inventory"
require_relative "method_digests"

module LockedFiles
  # The evidence of each named file of the lock's gems, or nil when a gem,
  # a file, or a marker is missing, or a method the markers sit in may
  # not stand. A block gets each path and source and gives what the
  # caller adds to that file's evidence, or nil to stop.
  #
  # `partial` names the paths whose markers are each a part of a line,
  # where the rest of the line is not what the contract reads.
  def self.evidence(lock, cache, files:, partial: [], &extra)
    packages = Inventory.packages(lock, cache)
    evidence = {}
    files.each do |name, paths|
      gem = packages.find { _1[:name] == name }
      return unless gem && gem[:sha256]
      each_source(File.join(cache, "#{gem.fetch(:id)}.gem"), paths.keys) do |path, source|
        markers = paths[path] or next
        evidence[path] = file_evidence(path, source, markers, gem[:id], part: partial.include?(path), &extra)
      end
      return unless paths.keys.all? { evidence[_1] }
    end
    evidence
  end

  # Each file of the archive with its text, in the archive's order. Ruby
  # files come from the texts the process keeps (Inventory.ruby_texts).
  def self.each_source(archive, wanted)
    if wanted.all? { _1.end_with?(".rb") }
      Inventory.ruby_texts(archive).each { |path, source| yield path, source.dup }
    else
      Inventory.sources(archive) { |path, entry| yield path, entry.read }
    end
  end

  def self.file_evidence(path, source, markers, gem, part: false)
    # When a caller takes another path, the lines of that path must all
    # stand together. A line of one path cannot supply another's callee.
    markers = markers.flat_map do |marker|
      next [marker] unless marker.is_a?(Array) && marker.first.is_a?(Array)

      choice = marker.find { |set| set.all? { MethodDigests.find(source, _1, part:) } }
      return unless choice

      choice
    end
    found = markers.map { |marker| Array(marker).filter_map { MethodDigests.find(source, _1, part:) }.first }
    return if found.include?(nil)
    added = block_given? ? yield(path, source) : {}
    return unless added
    return unless MethodDigests.reviewed?(gem, path, source, markers, found.map(&:succ))
    { gem:, sha256: Digest::SHA256.hexdigest(source), lines: found.map(&:succ) }.merge(added)
  end
end

# frozen_string_literal: true
# rbs_inline: enabled

require "set"
require_relative "diagnosis"
require_relative "results"

module Sigfactory
  # One line per variable that may be nil. The checker still reports every
  # call, so JSON can keep their positions even when text and the shelf agree.
  class NilReads
    # A block argument can hide a local. Treat its binding as a boundary
    # too, so a read outside the block never stands for a read inside it.
    # @rbs node: untyped
    # @rbs type: String?
    # @rbs parents: Hash[untyped, untyped]
    #: (untyped, String?, Hash[untyped, untyped]) -> String?
    def self.key(node, type, parents)
      return unless node&.type == :send && type && Results.arms(type).include?("nil")

      receiver = node.children.first
      return unless receiver && %i[lvar ivar].include?(receiver.type)

      name = receiver.children.first
      scope = node
      while (scope = parents[scope])
        break if %i[def defs].include?(scope.type)
        return if %i[class module sclass].include?(scope.type)
        if receiver.type == :lvar && %i[block numblock itblock].include?(scope.type)
          return if scope.type != :block || scope.children[1].children.any? { _1.children.first == name }
        end
      end
      return unless scope

      at = receiver.loc.expression.begin_pos
      start = scope.loc.expression.begin_pos
      write = start
      parents.each_key do |other|
        next unless %i[lvasgn ivasgn match_var].include?(other.type) && other.children.first == name

        pos = other.loc.expression.end_pos
        write = pos if pos > write && pos < at
      end
      "#{start}/#{name}/#{write}"
    end

    # @rbs @rows: Array[Diagnostic]
    # @rbs @groups: Hash[[String, String], Array[Diagnostic]]

    # @rbs rows: Array[Diagnostic]
    #: (Array[Diagnostic]) -> void
    def initialize(rows)
      @rows = rows
      @groups = {} #: Hash[[String, String], Array[Diagnostic]]
      rows.each do |row|
        key = row.nil_read or next
        bucket = [row.path, key] #: [String, String]
        @groups[bucket] ||= []
        @groups.fetch(bucket) << row
      end
    end

    # @rbs row: Diagnostic
    #: (Diagnostic) -> Array[Diagnostic]
    def group(row)
      key = row.nil_read
      key ? @groups.fetch([row.path, key]) : [row]
    end

    #: () -> Array[Diagnostic]
    def firsts = @rows.select { group(_1).first.equal?(_1) }

    # @rbs row: Diagnostic
    #: (Diagnostic) -> String
    def line(row)
      later = group(row).drop(1)
      return row.to_s if later.empty?

      "#{row} (#{later.size} later #{later.size == 1 ? "read" : "reads"} at #{later.map(&:line).join(", ")})"
    end

    # @rbs printed: Array[Diagnostic]
    #: (Array[Diagnostic]) -> Array[Hash[Symbol, untyped]]
    def entries(printed)
      visible = printed.map(&:object_id).to_set
      @rows.filter_map do |row|
        reads = group(row)
        first = reads.fetch(0)
        next unless visible.include?(first.object_id)
        next row.to_h if reads.one?

        id = "#{first.path}:#{first.line}:#{first.column}"
        row.to_h.merge(first.equal?(row) ? { finding_id: id } : { folded_into: id })
      end
    end
  end
end

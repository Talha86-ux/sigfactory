# frozen_string_literal: true

# Compares the errors of the last stage of two runs of the portable check:
#   ruby verification/targets/compare.rb <first output folder> <second output folder>
# It prints the errors only the first run has, the errors only the second
# has, with the count of each, and the untyped calls of each run. Two errors
# are the same when their path, line, column, id, and message are the same.

require_relative "last_stage"

module Compare
  def self.lines(first, second)
    before = LastStage.read(first)
    after = LastStage.read(second)
    gone = before.errors - after.errors
    came = after.errors - before.errors
    lines = ["#{before.name} #{before.errors.size} errors -> #{after.name} #{after.errors.size} errors"]
    lines << "untyped calls #{before.untyped} -> #{after.untyped}" if before.untyped && after.untyped
    lines << "only in the first (#{gone.size}):"
    lines.concat(gone.sort_by(&:order).map { "  #{_1.place} #{_1.id} #{_1.message}" })
    lines << "only in the second (#{came.size}):"
    lines.concat(came.sort_by(&:order).map { "  #{_1.place} #{_1.id} #{_1.message}" })
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: compare.rb <first output folder> <second output folder>" unless ARGV.size == 2
  puts Compare.lines(*ARGV)
end

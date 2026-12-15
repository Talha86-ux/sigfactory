# frozen_string_literal: true

# Groups the errors of the last stage of one run of the portable check:
#   ruby verification/targets/groups.rb <output folder>
# A group is the diagnostic id and the message with each quoted type or
# name replaced by a mark, so one kind of error at many places is one
# group. It prints the groups largest first, each with its count and its
# first three places.

require_relative "last_stage"

module Groups
  MARK = "`_`"
  SHOWN = 3

  # The message with each text between backquotes, as the checker quotes
  # a type or a name, replaced by the mark.
  def self.shape(message) = message.gsub(/`[^`]*`/, MARK)

  def self.lines(folder)
    stage = LastStage.read(folder)
    groups = stage.errors.group_by { [_1.id, shape(_1.message)] }
    ordered = groups.sort_by { |(id, shape), errors| [-errors.size, id, shape] }
    lines = ["#{stage.name}: #{stage.errors.size} errors in #{groups.size} groups"]
    ordered.each do |(id, shape), errors|
      lines << "#{errors.size} #{id} #{shape}"
      lines.concat(errors.sort_by(&:order).first(SHOWN).map { "  #{_1.place}" })
    end
    lines
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: groups.rb <output folder>" unless ARGV.size == 1
  puts Groups.lines(ARGV.first)
end

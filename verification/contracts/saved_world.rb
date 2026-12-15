# frozen_string_literal: true

# The saved world: the signatures of a run with each reader written as a
# saved record gives it, where a contract said so (`page.when_saved`).
#
# The signatures keep the nil of a reader that is nil only until its
# record is saved, because a record from `new` gives it. The checker then
# refuses every call on such a reader, also where the record is one that
# the database holds. So the pipeline checks an application twice, with
# the signatures as written and with the saved world, and tells the two
# kinds of error apart by what the checker itself says:
#
#   first    the errors of the saved world: they stand for a saved record
#   second   the errors of the signatures as written that the saved world
#            does not have at the same place: only the kept nil gives them
#
# No rule here says which error is about a nil. The checker decides, with
# its own flow typing, for receivers, arguments, and locals alike.
#
# Boundary: this file reads and writes signature text. It knows no gem
# and no application, and it runs no checker: `groups` takes the errors
# of two runs that the pipeline made.

require "rbs"
require "set"

module Contracts
  module SavedWorld
    # The text of the saved world, the readers that were written anew,
    # and the readers that were left as they are, each with the reason.
    World = Struct.new(:text, :written, :left, keyword_init: true)

    # `readers` are rows of `owner`, `reader`, `written`, and `gives`
    # (Pipeline#saved_readers). A reader is written anew only where the
    # signatures declare it once, with no parameter, and with the type
    # the contract named: a later stage that gave the reader another type
    # says something else about it, and only that stage knows what a
    # saved record gives then.
    def self.of(text, readers)
      return World.new(text:, written: [], left: []) if readers.empty?
      _, _, declarations = RBS::Parser.parse_signature(text)
      declared = Hash.new { |hash, key| hash[key] = [] }
      each_reader(declarations, "") { |owner, member| declared[[owner, member.name.to_s]] << member }
      edits = []
      written, left = readers.partition do |row|
        members = declared[[row.fetch(:owner), row.fetch(:reader)]]
        returned = members.one? ? plain_return(members.first) : nil
        reason = if members.empty? then "no reader is declared"
        elsif !members.one? then "the reader is declared #{members.size} times"
        elsif returned.nil? then "the reader takes a parameter or has more than one overload"
        elsif returned.to_s != row.fetch(:written) then "the reader is written as #{returned}"
        end
        row[:left] = reason if reason
        edits << [returned.location, enclosed(row.fetch(:gives), returned)] unless reason
        reason.nil?
      end
      saved = text.dup
      edits.sort_by { -_1.first.start_pos }.each { |location, type| saved[location.start_pos...location.end_pos] = type }
      RBS::Parser.parse_signature(saved)
      World.new(text: saved, written:, left:)
    end

    # The two groups of the errors of one application, from the
    # diagnostics of the signatures as written (`kept`) and of the saved
    # world (`saved`), each a row with `path`, `line`, `column`, `id`, and
    # `severity`. `uncovered` are the errors that only the saved world
    # has: the checker stops at the first refusal of an expression, so
    # the nil hid them. They stand for a saved record, and so they are in
    # the first group too.
    def self.groups(kept, saved)
      at = ->(row) { row.values_at(:path, :line, :column, :id) }
      errors = ->(rows) { rows.select { _1.fetch(:severity).to_s == "error" }.uniq }
      first = errors.(saved)
      held = first.to_set(&at)
      known = errors.(kept).to_set(&at)
      { first:, second: errors.(kept).reject { held.include?(at.(_1)) }, uncovered: first.reject { known.include?(at.(_1)) } }
    end

    class << self
      private

      # Each instance method of each class and module, with the absolute
      # name of its owner. A nested declaration is named from the one
      # around it.
      def each_reader(declarations, outer, &block)
        declarations.each do |declaration|
          next unless declaration.is_a?(RBS::AST::Declarations::Class) || declaration.is_a?(RBS::AST::Declarations::Module)
          name = declaration.name.to_s
          owner = name.start_with?("::") ? name : "#{outer}::#{name}"
          declaration.members.each do |member|
            block.call(owner, member) if member.is_a?(RBS::AST::Members::MethodDefinition) && member.kind == :instance
          end
          each_reader(declaration.members, owner, &block)
        end
      end

      # The type as it stands in the place of another. The text of a union
      # stands between parentheses that are not part of it, and a method
      # type ends at a bare `|`. So a union that takes the place of a
      # type with no such parentheses brings its own.
      def enclosed(type, replaced)
        open = [RBS::Types::Union, RBS::Types::Intersection]
        open.any? { RBS::Parser.parse_type(type).is_a?(_1) } && open.none? { replaced.is_a?(_1) } ? "(#{type})" : type
      end

      # The return type of a method that is written as one overload with
      # no parameter, no block, and no type parameter, or nil.
      def plain_return(member)
        return unless member.overloads.one? && !member.overloading?
        type = member.overloads.first.method_type
        function = type.type
        return unless type.type_params.empty? && type.block.nil? && function.is_a?(RBS::Types::Function)
        function.return_type if function.each_param.none?
      end
    end
  end
end

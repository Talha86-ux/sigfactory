# frozen_string_literal: true

# The contract of pluck by column name on a model, its relation, its
# collection, and its relation after a left join: one column gives an
# Array of that column's type, two columns an Array of pairs in the order
# asked for, the same column twice included, and three or more an Array
# of untyped rows. README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads each sheet's `pluck` and `stored` tables, the
# model's schema columns, the class methods its own body defines, and the
# arms a left join adds (`left_arms`, which the joins contract says). It
# loads no gem; column_plucks_conformance.rb plucks on the bundle's own
# Active Record.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"

module Contracts
  class ColumnPlucks < Contract
    about "pluck of one column gives an Array of the column's type, of two columns an Array of pairs in the order asked for, and of three or more an Array of untyped rows, on the class, a relation, a collection, and a left-joined relation."
    # It reads the keys of `pluck` and `stored`, which stand whole on each
    # sheet when the members come, and the left join's arms, which the
    # joins contract (joined_relations) puts there.
    after "joined_relations"

    stands_on "activerecord",
      "lib/active_record/relation/calculations.rb" => ["def pluck(*column_names)", "type_cast_pluck_values(result, columns)"]
    at_run_time "column_names", :argument
    # It plucks pairs on a table of its own in memory.
    observed_by "column_plucks_conformance"
    assumes "Ordinary Active Record pluck, with no custom pluck on the relation",
      "A model that defines pluck on its class keeps its own"

    # What the conformance must have seen for the members to stand.
    SEEN = %i[ordered flipped duplicate nil_kept].to_h { [_1, true] }.freeze

    def self.on_class(members) = members.gsub(/^  def /, "  def self.")

    # Two columns come back as a pair in the order asked for, including a
    # column asked for twice. A column stays nil when the row has no value
    # there. Three or more stay an untyped row: every ordered triple would
    # grow with the cube of the columns.
    def self.pluck_arms(types)
      return [] if types.empty?
      names = types.keys.map { ":#{_1}" }.join(" | ")
      single = types.map { |field, type| "(:#{field}) -> ::Array[#{type}]" }
      pair = types.flat_map do |left, left_type|
        types.map do |right, right_type|
          "(:#{left}, :#{right}) -> ::Array[[(#{left_type}), (#{right_type})]]"
        end
      end
      rest = "((#{names}), (#{names}), (#{names}), *(#{names})) -> ::Array[::Array[untyped]]"
      single + pair + [rest]
    end

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      page.observed(**SEEN)
      page.note(models: sheets.map { plucks(_1) })
    end

    # The members of one sheet, and its row of the report.
    def self.plucks(sheet)
      # A column no type is read for plucks untyped values.
      pluck_untyped = sheet.model.fetch(:columns).filter_map { _1.fetch(:name).to_s unless _1[:type] }
        .select { _1.match?(PortableSchema::IDENT) && !sheet.pluck.key?(_1) }.uniq
      untyped = pluck_untyped.to_h { [_1, "untyped"] }
      # The class and a relation read the table's rows; a collection maps
      # its loaded records, which can be built and not saved.
      rows = sheet.pluck.merge(sheet.stored.slice(*sheet.pluck.keys))
      text = lambda do |types|
        arms = pluck_arms(types.merge(untyped))
        arms.empty? ? "" : "  def pluck: #{arms.join("\n    | ")}\n"
      end
      class_pluck = !sheet.overridden.include?(:pluck)
      sheet.member(:pluck, on_class(text.(rows)), on: %i[model]) if class_pluck
      sheet.member(:pluck, text.(sheet.pluck), on: %i[collection])
      sheet.member(:pluck, text.(rows), on: %i[relation])
      left_arms = sheet.facts.fetch(:left_arms)
      sheet.member(:pluck, "  def pluck: #{(left_arms.map(&:last) + pluck_arms(rows)).join("\n    | ")}\n", on: %i[left]) if left_arms.any?
      { name: sheet.name, plucked: sheet.pluck, rows: rows.merge(untyped), loaded: sheet.pluck.merge(untyped), class_pluck:,
        collection: sheet.facts.fetch(:collection) }
    end

    # The first two columns of a model with distinct types the signatures
    # name.
    def self.pluck_pair(types)
      types.to_a.combination(2).find { |(_, left), (_, right)| left != right && left.match?(/\A::/) && right.match?(/\A::/) }
        &.map(&:first)
    end

    # The uses of one model with two columns of distinct types: one
    # column, a pair, the same column twice, and three columns; and the
    # pair asked for in one order and taken in the other, which is refused.
    def self.examples(probe, report)
      row = report.fetch("models").find { pluck_pair(_1.fetch("plucked")) } or return
      owner = "::#{row.fetch('name')}"
      left, right = pluck_pair(row.fetch("plucked"))
      left_type, right_type = row.fetch("plucked").values_at(left, right)
      probe.accepts "#{owner}.pluck(:#{left})", as: "::Array[#{left_type}]"
      probe.accepts "#{owner}.pluck(:#{left}, :#{right})", as: "::Array[[(#{left_type}), (#{right_type})]]"
      probe.accepts "#{owner}.pluck(:#{left}, :#{left})", as: "::Array[[(#{left_type}), (#{left_type})]]"
      probe.refuses "#{owner}.pluck(:#{left}, :#{right})", as: "::Array[[(#{right_type}), (#{left_type})]]"
      probe.accepts "#{owner}.pluck(:#{left}, :#{right}, :#{left})", as: "::Array[::Array[untyped]]"
    end

    # For the class, a relation, and a collection that got pluck, Lean
    # decides that the overloads are each column alone, each ordered pair,
    # and the untyped row, in the order the rule writes them.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        rows, loaded = model.values_at("rows", "loaded")
        [[owner, :singleton, rows, model.fetch("class_pluck")], ["#{owner}::_Query", :instance, rows, true],
          ["#{owner}::_Rows", :instance, loaded, model.fetch("collection")]].each do |declaration, kind, columns, written|
          next unless written
          overloads = signatures.methods(declaration, :pluck, kind:).flat_map(&:overloads).map { decode(lean, _1.method_type) }
          expected = columns.map { |name, type| lean.tuple(lean.word(name), lean.string(RBS::Parser.parse_type(type).to_s)) }
          lean.decide "pluckWritten", lean.list(expected), lean.list(overloads),
            about: "#{declaration}#{kind == :singleton ? '.' : '#'}pluck gives each column, each ordered pair, and the untyped row"
        end
      end
    end

    class << self
      private

      # One written overload, in the words of the model.
      def decode(lean, type)
        function = type.type
        returned = function.return_type
        return ".other" unless type.type_params.empty? && !type.block && function.optional_positionals.empty? &&
          function.required_keywords.empty? && function.optional_keywords.empty? && !function.rest_keywords &&
          returned.is_a?(RBS::Types::ClassInstance) && returned.name.to_s == "::Array" && returned.args.one?
        element = returned.args.first
        if function.rest_positionals
          unions = function.required_positionals.map(&:type) + [function.rest_positionals.type]
          listed = unions.map { |union| union.is_a?(RBS::Types::Union) ? union.types.map { symbol(_1) } : [symbol(union)] }
          return ".other" unless unions.size == 4 && listed.uniq.one? && !listed.first.include?(nil) && element.to_s == "::Array[untyped]"
          return "(.rest #{lean.words(listed.first)})"
        end
        names = function.required_positionals.map { symbol(_1.type) }
        return ".other" if names.include?(nil)
        case names.size
        when 1 then "(.single #{lean.word(names.first)} #{lean.string(element.to_s)})"
        when 2
          return ".other" unless element.is_a?(RBS::Types::Tuple) && element.types.size == 2
          "(.pair #{lean.word(names.first)} #{lean.word(names.last)} #{lean.string(element.types.first.to_s)} #{lean.string(element.types.last.to_s)})"
        else ".other"
        end
      end

      def symbol(type)
        type.literal.to_s if type.is_a?(RBS::Types::Literal) && type.literal.is_a?(Symbol)
      end
    end
  end
end

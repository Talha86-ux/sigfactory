# frozen_string_literal: true

# The contract of pluck on a NOT NULL column: the class and a relation
# read the table's rows, so each element is a value. README.md beside
# this file says what it stands on.
#
# It puts the element type on the sheets (`stored`), and the pluck
# contract (column_plucks) writes it into the pluck of the class, of a relation, and of a
# left-joined relation. The pluck of a collection keeps the nil: a
# collection maps its loaded records, and a record built on it and not
# saved gives nil. The reader of the column, and `[]`, keep it too.
#
# Boundary: this file reads the sheets of the model query stage and the
# schema facts of each model. It loads no gem;
# plucked_columns_conformance.rb plucks on the bundle's own Active Record.

require_relative "../../../contract"
require_relative "../saved_column_readers/saved_column_readers"

module Contracts
  class PluckedColumns < Contract
    about "pluck of a NOT NULL integer, string, text, boolean, or datetime column on the class or on a relation gives a value for each row; on a collection it can give nil for a record built and not saved."
    # The columns' types stand on the sheets at this place, and the
    # families after it write the pluck.
    after "model_keys"

    stands_on "activerecord",
      "lib/active_record/relation/calculations.rb" => [
        "ActiveRecord::Calculations#pluck: result = records.pluck(*column_names)",
        "ActiveRecord::Calculations#pluck: type_cast_pluck_values(result, columns)",
        "ActiveRecord::Calculations#type_cast_pluck_values: result.cast_values(cast_types)"
      ],
      "lib/active_record/result.rb" => ["ActiveRecord::Result#cast_values: type.deserialize(value)", "ActiveRecord::Result#cast_values: Array.new(values.size) { |i| types[i].deserialize(values[i]) }"]
    stands_on "activemodel",
      "lib/active_model/type/value.rb" => ["ActiveModel::Type::Value#deserialize: cast(value)", "ActiveModel::Type::Value#cast: cast_value(value) unless value.nil?"],
      "lib/active_model/type/integer.rb" => ["ActiveModel::Type::Integer#deserialize: return if value.blank?", "ActiveModel::Type::Integer#deserialize: value.to_i"],
      "lib/active_model/type/string.rb" => ["ActiveModel::Type::String#cast_value: when ::String then ::String.new(value)", "ActiveModel::Type::String#cast_value: else value.to_s"],
      "lib/active_model/type/boolean.rb" => ['ActiveModel::Type::Boolean#cast_value: if value == ""', "ActiveModel::Type::Boolean#cast_value: !FALSE_VALUES.include?(value)"]
    # A lock whose datetime codec reads otherwise keeps the other kinds.
    stands_on "activemodel", part: :datetime,
      "lib/active_model/type/date_time.rb" => ["ActiveModel::Type::DateTime#cast_value: fast_string_to_time(value) || fallback_string_to_time(value)"]
    stands_on "activerecord", part: :datetime,
      "lib/active_record/attribute_methods/time_zone_conversion.rb" => ["ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize: convert_time_to_time_zone(super)"]
    at_run_time "cast_types", assumed: "the type of each plucked column is the one Active Record gives the column's kind: the contract leaves out a column that the model normalizes or decodes, and one whose pluck a stage before wrote with another type"
    at_run_time "FALSE_VALUES", assumed: "the set of false values does not hold the values that the boolean type writes for true"
    at_run_time "records", assumed: "a relation of the class is loaded only from the table, and no code assigns nil to a column of a loaded record before the pluck"
    # It plucks a column of each kind on a table of its own through the
    # class, a where, and a loaded relation, and hands over the kinds
    # whose elements were values.
    observed_by "plucked_columns_conformance"
    assumes "Each stored value is one that the column's own type wrote: a row that other SQL wrote can hold a value that the type reads as nil",
      "The code does not assign nil to a column of a record in a loaded relation before it plucks the relation"

    KINDS = SavedColumnReaders::KINDS

    def self.write(page)
      sheets = page.models
      columns = sheets.flat_map { |sheet| plucked(sheet).map { [sheet, _1] } }
      return if columns.empty?
      seen = page.observed.fetch("kinds").map(&:to_sym)
      kinds = seen.select { _1 != :datetime || page.part?(:datetime) }
      rows = columns.filter_map do |sheet, column|
        kind = column.fetch(:kind)
        next unless kinds.include?(kind)
        sheet.key(column.fetch(:name), stored: KINDS.fetch(kind).last)
        { model: sheet.name, column: column.fetch(:name), kind: }
      end
      page.note(columns: rows, kinds:)
    end

    # PluckedColumns.lean holds the kinds the conformance saw give a
    # value for each row to every kind the model knows, and each column
    # the run typed to a kind it saw.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations").fetch("kinds")
      columns = report.fetch("columns").map { _1.fetch("kind").to_s }
      lean.decide "agrees", lean.tags(seen), lean.tags(columns),
        about: "Every kind gave a value for each row, and each typed column is of a kind that did."
    end

    class << self
      # The columns of one sheet that the contract speaks of: those that
      # a saved record reads as a value (saved_column_readers), whose
      # pluck is still the column's own type.
      def plucked(sheet)
        SavedColumnReaders.saved_columns(sheet.model).select { sheet.pluck[_1.fetch(:name)] == _1.fetch(:type) }
      end
    end
  end
end

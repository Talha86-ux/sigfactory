# frozen_string_literal: true

# The contract of the reader of a NOT NULL column: it is nil only until
# its record is saved. README.md beside this file says what it stands on.
#
# It writes no signature. The reader keeps its nil in the signatures,
# because a record from `new` gives nil. The contract says what a saved
# record gives (`page.when_saved`), and the pipeline writes the saved
# world from that and lists apart the errors that only the kept nil
# gives. SavedColumnReaders.lean is the record across its phases, and
# Lean decides that each column the contract named is one of which it
# proves a value once the record is saved.
#
# Boundary: this file reads the schema facts of each model. It loads no
# gem; saved_column_readers_conformance.rb saves and loads a record on
# the bundle's own Active Record.

require "rbs"
require_relative "../../../contract"

module Contracts
  class SavedColumnReaders < Contract
    about "The reader of a NOT NULL integer, string, text, boolean, or datetime column gives a value on a saved record: it is nil only until the record is saved."
    # It reads the facts of the models, which stand before the first
    # place, and no signature. The last place holds every reader.
    after "with_application"

    stands_on "activemodel",
      "lib/active_model/attribute.rb" => ["ActiveModel::Attribute::FromDatabase#type_cast: type.deserialize(value)"],
      "lib/active_model/type/value.rb" => ["ActiveModel::Type::Value#deserialize: cast(value)", "ActiveModel::Type::Value#cast: cast_value(value) unless value.nil?"],
      "lib/active_model/type/integer.rb" => ["ActiveModel::Type::Integer#deserialize: return if value.blank?", "ActiveModel::Type::Integer#deserialize: value.to_i"],
      "lib/active_model/type/string.rb" => ["ActiveModel::Type::String#cast_value: when ::String then ::String.new(value)", "ActiveModel::Type::String#cast_value: else value.to_s"],
      "lib/active_model/type/boolean.rb" => ['ActiveModel::Type::Boolean#cast_value: if value == ""', "ActiveModel::Type::Boolean#cast_value: !FALSE_VALUES.include?(value)"]
    # A lock whose datetime codec reads otherwise keeps the other kinds.
    stands_on "activemodel", part: :datetime,
      "lib/active_model/type/date_time.rb" => ["ActiveModel::Type::DateTime#cast_value: fast_string_to_time(value) || fallback_string_to_time(value)"]
    stands_on "activerecord", part: :datetime,
      "lib/active_record/attribute_methods/time_zone_conversion.rb" => ["ActiveRecord::AttributeMethods::TimeZoneConversion::TimeZoneConverter#deserialize: convert_time_to_time_zone(super)"]
    at_run_time "type", assumed: "the type of the attribute is the one Active Record gives the column's kind: the contract leaves out a column that the model normalizes or decodes, and one whose reader a later stage wrote with another type"
    at_run_time "FALSE_VALUES", assumed: "the set of false values does not hold the values that the boolean type writes for true"
    # It saves a record of each kind on a table of its own, loads it, and
    # hands over the kinds whose reader gave a value.
    observed_by "saved_column_readers_conformance"
    assumes "Each stored value is one that the column's own type wrote: a row that other SQL wrote can hold a value that the type reads as nil, such as an empty string in a boolean column or a zero date",
      "The code does not assign nil to the attribute of a saved record",
      "The reader runs on a record that the database holds: a callback before the first save, and code on a record from `new`, can see the nil"

    # The type each kind of column is written with, as the stages before
    # write it, and what a saved record gives.
    KINDS = {
      integer: %w[::Integer? ::Integer], bigint: %w[::Integer? ::Integer],
      string: %w[::String? ::String], text: %w[::String? ::String], boolean: %w[bool? bool],
      datetime: ["(::Time | ::ActiveSupport::TimeWithZone | nil)", "(::Time | ::ActiveSupport::TimeWithZone)"]
    }.freeze

    def self.write(page)
      columns = page.report.fetch(:models).flat_map { |model| saved_columns(model).map { [model, _1] } }
      return if columns.empty?
      seen = page.observed.fetch("kinds").map(&:to_sym)
      kinds = seen.select { _1 != :datetime || page.part?(:datetime) }
      rows = columns.filter_map do |model, column|
        kind = column.fetch(:kind)
        next unless kinds.include?(kind)
        written, gives = KINDS.fetch(kind)
        page.when_saved(model.fetch(:owner), column.fetch(:name), written:, gives:, because: "#{model.fetch(:table)}.#{column.fetch(:name)} is NOT NULL")
        { model: model.fetch(:owner), column: column.fetch(:name), kind:, required: column.fetch(:required), plain: plain?(column) }
      end
      page.note(columns: rows, kinds:)
    end

    # Each named column is NOT NULL, plain, and of a kind the conformance
    # saw, and the signatures still write its reader with nil, as the
    # phases before a save need.
    def self.certify(lean, report, signatures)
      kinds = report.fetch("kinds")
      columns = report.fetch("columns").map do |row|
        kind = row.fetch("kind")
        written = RBS::Parser.parse_method_type("() -> #{KINDS.fetch(kind.to_sym).first}").to_s
        unless signatures.overloads("::#{row.fetch('model')}", row.fetch("column"), kind: :instance).include?(written)
          raise "Changed reader of #{row.fetch('model')}##{row.fetch('column')}"
        end
        lean.record(kind: lean.tag(kind), required: row.fetch("required").to_s, plain: row.fetch("plain").to_s)
      end
      lean.decide "allNamed", lean.tags(kinds), lean.list(columns), about: "each named column gives a value once its record is saved"
    end

    class << self
      # The columns of one model that the contract speaks of: NOT NULL,
      # of a kind it knows, typed by the stages before as that kind is,
      # and read with nothing between the column's type and the reader.
      def saved_columns(model)
        model.fetch(:columns).select do |column|
          written, = KINDS[column[:kind]]
          column[:required] && written && column[:type] == written && !column[:normalization] && plain?(column)
        end
      end

      private

      # A datetime column has the codec of its kind; any other codec
      # decodes the stored value into something else.
      def plain?(column) = column[:codec].nil? || (column[:kind] == :datetime && column[:codec].to_s == "datetime")
    end
  end
end

# frozen_string_literal: true

# The contract of a record's column writers (`column=`): each column
# whose writer is Active Record's takes and returns the type of its
# `create_attributes` field, where `Model.new` is typed or a booted copy
# of the application lists the writers defined above Active Record.
# README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads each model's schema columns, its booted
# writer list (if any), its `write` table, its `class_construct`,
# `enums`, and `aliases` facts, and its own instance defs. It loads no
# gem; column_writers_conformance.rb runs column writers on the bundle's
# own Active Record.

require "rbs"
require_relative "../../../contract"

module Contracts
  class ColumnWriters < Contract
    about "Each column whose writer is Active Record's takes the type of its create_attributes field and returns the value it was handed, where Model.new is typed or a booted copy lists custom writers above Active Record."
    # The constructor guard must stand on the sheet before we read it.
    after "construction"

    stands_on "activemodel",
      "lib/active_model/attribute_assignment.rb" => ['setter = :"#{k}="', "public_send(setter, v)"]
    at_run_time "public_send(setter, v)",
      guarded: "the contract writes a column writer only when Model.new is typed or a booted copy lists writers above Active Record, and skips enums, aliases, and writers defined by the class or its mixins"
    # It calls each writer with public_send, as assign_attributes does, on
    # a table of its own in memory: the writer returns the value it was
    # handed, the column holds it (nil clears a filled column), and the
    # record matches one built through Model.new with the key in the hash.
    observed_by "column_writers_conformance"
    assumes "Ordinary Active Record generated column writers and Active Model attribute assignment",
      "No custom writer added dynamically after boot unless listed by the booted copy"

    TIME_FIELDS = %i[datetime timestamp].freeze

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      candidates = sheets.map do |sheet|
        class_construct = sheet.facts.fetch(:class_construct)
        booted = sheet.model[:booted_writers]
        writers = if class_construct || booted
                    own = sheet.instance_defs + (booted || [])
                    skipped = sheet.facts.fetch(:enums).map { _1.fetch(:name) } + sheet.facts.fetch(:aliases).map { _1.fetch(:name) }
                    typed_columns(sheet.model).reject { skipped.include?(_1) || own.include?("#{_1}=") }
                  else
                    []
                  end
        [sheet, writers, class_construct, !class_construct && !!booted]
      end
      page.observed(writer: true) if candidates.any? { |_, writers, _, _| writers.any? }
      rows = candidates.filter_map do |sheet, writers, class_construct, writers_booted|
        fields = sheet.write
        writers.each { |column| sheet.member(:writers, "  def #{column}=: (#{fields.fetch(column)}) -> (#{fields.fetch(column)})\n", on: %i[model]) }
        sheet.found(writers:, writers_booted:)
        next if writers.empty?
        { name: sheet.name, class_construct:, writers_booted:,
          writers: writers.map { |column| { column:, type: fields.fetch(column) } } }
      end
      page.note(models: rows)
    end

    # The use of one integer column writer: a valid integer, nil, and a
    # refused string. The subject of these uses is what the writer takes.
    # The checker types an assignment expression (`record.count = 1`) as
    # its right side, as Ruby gives it, so `as:` here holds whatever the
    # signature says the writer returns: the same uses pass against a
    # writer declared to return a Symbol. The returned half of the
    # signature is reached only by a call that names the writer, such as
    # public_send, which the checker types untyped; the conformance
    # observes that half.
    def self.examples(probe, report)
      row = report.fetch("models").find { _1.fetch("writers").any? { |w| w.fetch("type") == "::Integer?" } } or return
      owner = "::#{row.fetch('name')}"
      column = row.fetch("writers").find { _1.fetch("type") == "::Integer?" }.fetch("column")
      probe.accepts "record.#{column} = 1", record: owner, as: "::Integer?"
      probe.accepts "record.#{column} = nil", record: owner, as: "::Integer?"
      probe.refuses "record.#{column} = \"one\"", record: owner, because: "Ruby::ArgumentTypeMismatch"
    end

    # For each model, Lean decides that the guard holds and every writer
    # in the report is declared with the exact type of its field.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        guarded = !!(model["class_construct"] || model["writers_booted"])
        expected = model.fetch("writers").map do |entry|
          column = entry.fetch("column")
          type = entry.fetch("type")
          ["#{column}=", RBS::Parser.parse_method_type("(#{type}) -> (#{type})").to_s]
        end
        actual = expected.filter_map do |method, _|
          overloads = signatures.overloads(owner, method, kind: :instance)
          [method, overloads.first] if overloads.one?
        end
        pairs = ->(list) { lean.list(list.map { |key, type| lean.tuple(lean.word(key), lean.string(type)) }) }
        lean.decide "writersVerified", guarded ? "true" : "false", pairs.(actual), pairs.(expected),
          about: "#{model.fetch('name')}: every column writer matches its create_attributes field under a guard", via: "writersVerified_keyed"
      end
    end

    class << self
      private

      # Columns that PortableModelQueries.attributes includes: those with
      # an input or reader type, plus datetime/timestamp columns handled
      # by the temporal codec.
      def typed_columns(model)
        model.fetch(:columns).filter_map do |column|
          type = column.fetch(:input_type, column[:type])
          if TIME_FIELDS.include?(column[:kind]) && (column[:reason] == "unsupported storage" || column[:codec] == :datetime)
            type = true
          end
          column.fetch(:name) if type
        end
      end
    end
  end
end

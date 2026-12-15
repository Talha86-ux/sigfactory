# frozen_string_literal: true

# The contract of a record's attribute index (`[]`) and stored-column
# writers: `record[:column]` reads each known column, enum, or alias
# with the type `pluck` gives it (or the stored schema type when the
# model replaces the reader by hand), with an untyped fallback for any
# other Symbol or String key, and adds Active Record's writer for a
# stored column whose reader was replaced and whose writer was not.
# README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads each model's schema facts, its `pluck`
# table, its writers fact, and its own instance defs. It loads no gem;
# attribute_index_conformance.rb runs `[]` on the bundle's own Active
# Record.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"

module Contracts
  class AttributeIndex < Contract
    about "A record's [] reads each known column, enum, or alias with its attribute type (and any other Symbol or String untyped), and keeps Active Record's writer for a stored column with a custom reader."
    # It reads sheet.pluck, sheet.facts[:writers], and sheet.instance_defs;
    # column_writers sets sheet.facts[:writers], so this runs after it.
    after "column_writers"

    # It runs [] on a column, an alias, an enum, a column whose reader the
    # model overrides, and an unknown key on tables of its own in memory.
    observed_by "attribute_index_conformance"
    assumes "Ordinary Active Record attribute [] lookup and generated attribute writers",
      "No custom [] override unless defined directly in the model's class body"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      rows = sheets.filter_map do |sheet|
        instance_defs = sheet.instance_defs
        next if instance_defs.include?("[]")
        pluck_types = sheet.pluck
        stored = sheet.model.fetch(:columns).filter_map do |column|
          kind = column[:kind]
          next unless column[:reason] == "explicit model definition" && PortableSchema::TYPES.key?(kind) && !pluck_types.key?(column[:name])
          [column.fetch(:name), PortableSchema::TYPES.fetch(kind)]
        end.to_h
        stored.each do |column, type|
          next if instance_defs.include?("#{column}=") || sheet.facts.fetch(:writers).include?(column)
          sheet.member(:index, "  def #{column}=: (#{type}) -> (#{type})\n", on: %i[model])
        end
        columns = pluck_types.merge(stored)
        arms = columns.map { |field, type| "(:#{field}) -> (#{type})" }
        sheet.member(:index, "  def []: #{(arms + ['(::Symbol | ::String) -> untyped']).join("\n    | ")}\n", on: %i[model])
        { name: sheet.name, columns: columns.to_a }
      end
      page.note(models: rows)
    end

    # For each model, Lean decides that `[]` ends with the untyped fallback
    # and gives every column in the report its expected return type.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        overloads = signatures.overloads(owner, "[]", kind: :instance)
        fallback = overloads.last || ""
        table = overloads.filter_map do |overload|
          type = RBS::Parser.parse_method_type(overload).type
          key = type.required_positionals.first&.type
          [key.literal.to_s, type.return_type.to_s] if type.required_positionals.one? && type.rest_positionals.nil? && key.is_a?(RBS::Types::Literal)
        end
        expected = model.fetch("columns").map { |field, type| [field, RBS::Parser.parse_type(type).to_s] }
        pairs = ->(list) { lean.list(list.map { |key, type| lean.tuple(lean.word(key), lean.string(type)) }) }
        lean.decide "indexed", pairs.(table), lean.string(fallback), pairs.(expected),
          about: "#{model.fetch('name')}: [] types every column and ends with the untyped fallback"
      end
    end
  end
end

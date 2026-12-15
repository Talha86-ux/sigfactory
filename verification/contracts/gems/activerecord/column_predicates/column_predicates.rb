# frozen_string_literal: true

# The contract of Active Record column predicates (`name?`) and dirty
# predicates (`name_changed?`, `name_previously_changed?`,
# `saved_change_to_name?`, `will_save_change_to_name?`): each returns
# `bool` unless the model defines the method itself or an earlier family
# on the sheet already declared it. README.md beside this file says what
# it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the predicate members on the sheets of the models
# (`page.models`), and the model query stage writes the sheets.
#
# Boundary: this file reads each model's schema columns, its own
# instance defs, and what earlier families declared on its sheet
# (`sheet.declares?`). It loads no gem; column_predicates_conformance.rb
# runs the predicates on the bundle's own Active Record.

require_relative "../../../contract"
require_relative "../../../../models/portable_schema"

module Contracts
  class ColumnPredicates < Contract
    about "Each column's query predicate (`name?`) and four dirty predicates (`name_changed?`, `name_previously_changed?`, `saved_change_to_name?`, `will_save_change_to_name?`) return bool unless already declared."
    # It reads the columns and checks sheet.declares? against families
    # before :predicates and :dirty, the enum members among them.
    after "enum_members"

    # It runs query and dirty predicates on tables of its own in memory.
    observed_by "column_predicates_conformance"
    assumes "Ordinary Active Record query and dirty attribute predicates",
      "No custom predicate override unless defined directly in the model's class body"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      rows = sheets.filter_map do |sheet|
        instance_defs = sheet.instance_defs
        predicates = []
        dirty_names = []
        sheet.model.fetch(:columns).each do |column|
          column_name = column.fetch(:name).to_s
          next unless column_name.match?(PortableSchema::IDENT)
          predicate = "#{column_name}?"
          unless instance_defs.include?(predicate) || sheet.declares?("  def #{predicate}:", upto: :predicates)
            sheet.member(:predicates, "  def #{predicate}: () -> bool\n", on: %i[model])
            predicates << predicate
          end
        end
        sheet.model.fetch(:columns).each do |column|
          column_name = column.fetch(:name).to_s
          next unless column_name.match?(PortableSchema::IDENT)
          ["#{column_name}_changed?", "#{column_name}_previously_changed?", "saved_change_to_#{column_name}?", "will_save_change_to_#{column_name}?"].each do |dirty|
            next if instance_defs.include?(dirty) || sheet.declares?("  def #{dirty}:", upto: :dirty)
            sheet.member(:dirty, "  def #{dirty}: (?from: untyped, ?to: untyped) -> bool\n", on: %i[model])
            dirty_names << dirty
          end
        end
        { name: sheet.name, predicates:, dirty: dirty_names } if predicates.any? || dirty_names.any?
      end
      page.note(models: rows)
    end

    # For each model, Lean decides that every emitted query predicate is
    # written as `() -> bool` and every emitted dirty predicate is written
    # as `(?from: untyped, ?to: untyped) -> bool`.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        predicates = model.fetch("predicates")
        dirty = model.fetch("dirty")
        written = (predicates + dirty).uniq.filter_map do |name|
          overloads = signatures.overloads(owner, name, kind: :instance)
          [name, overloads.join(" | ")] unless overloads.empty?
        end
        lean.decide "declared",
          lean.list(written.map { |name, type| lean.tuple(lean.word(name), lean.string(type)) }),
          lean.words(predicates),
          lean.words(dirty),
          about: "#{model.fetch('name')}: column and dirty predicates return bool"
      end
    end
  end
end

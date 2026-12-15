# frozen_string_literal: true

# The contract of an Active Record enum's members: a model that says
# `enum :name, mapping` over a string or integer column reads the label
# or nil, takes a label, its symbol, or a stored code, and declares the
# `enum` call itself. README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads the enums the stage found on each sheet
# (`sheet.facts[:enums]`, from models/portable_enum.rb). Those facts stay
# with the stage, because the column writers and the query keys read
# them too. It loads no gem; enum_members_conformance.rb runs the enums
# on the bundle's own Active Record.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_enum"

module Contracts
  class EnumMembers < Contract
    about "An enum over a string or integer column reads one of its labels or nil, and takes a label, its symbol, a stored code, or nil."
    # The enums are on the sheets before the members come.
    after "model_members"

    stands_on "activerecord",
      "lib/active_record/enum.rb" => [
        "def enum(name, values = nil, **options)", "enum_values[label] = value",
        "mapping.key(subtype.deserialize(value))", "subtype.serialize(mapping.fetch(value, value))",
        "pairs = values.respond_to?(:each_pair) ? values.each_pair : values.each_with_index",
        "unless value.blank? || mapping.has_key?(value) || mapping.has_value?(value)"
      ]
    stands_on "activemodel",
      "lib/active_model/type/integer.rb" => ["def serialize(value)", "int = value.to_i", "return if non_numeric_string?(value)"]
    at_run_time "value", :argument
    # It stores and reads enums of both storages on tables of its own.
    observed_by "enum_members_conformance"
    assumes "Ordinary Active Record enum declarations with no custom attribute type on the column"

    # What the conformance must have seen for the members to stand.
    SEEN = %i[string_round_trip string_legacy integer_query integer_legacy shared_code loaded_label negative_code
      label_string label_symbol stored_code cleared refused_symbol refused_code].to_h { [_1, true] }.freeze
    # What the report keeps of each enum, for examples and certify.
    KEPT = %i[name mapping storage read write definition default].freeze

    def self.write(page)
      rows = page.models.filter_map do |sheet|
        enums = sheet.facts.fetch(:enums)
        next if enums.empty?
        members = enums.flat_map { PortableEnum.members(_1) }
        # Several enums of one model are overloads of one `self.enum`.
        macros = members.grep(/def self\.enum:/).map { _1.delete_prefix("  def self.enum: ") }
        members.reject! { _1.include?("def self.enum:") }
        members << "  def self.enum: #{macros.join("\n    | ")}" unless macros.empty?
        sheet.member(:enums, members.join("\n") + "\n", on: %i[model])
        probed = !sheet.overridden.include?(:where) && !sheet.overridden.include?(:create!)
        { name: sheet.name, probed:, enums: enums.map { _1.slice(*KEPT) } }
      end
      page.observed(**SEEN) unless rows.empty?
      page.note(models: rows)
    end

    # One enum of each storage, on a model whose create! and where are the
    # class's: a label is taken, a raw filter plucks labels or nil, and a
    # code that no label has is refused.
    def self.examples(probe, report)
      candidates = report.fetch("models").select { _1["probed"] }.flat_map { |model| model.fetch("enums").map { [model, _1] } }
      candidates.uniq { |_, enum| enum.fetch("storage") }.each do |model, enum|
        owner, field = "::#{model.fetch('name')}", enum.fetch("name")
        storage = enum.fetch("mapping").values
        unknown = enum.fetch("storage") == "integer" ? (0..storage.size).find { !storage.include?(_1) }.to_s : '"not a registered value"'
        probe.accepts "#{owner}.create!(#{field}: #{enum.fetch('mapping').keys.first.to_sym.inspect})", as: owner
        probe.accepts "#{owner}.where(#{field}: #{unknown}).pluck(:#{field})", as: "::Array[#{enum.fetch('read')}]"
        probe.refuses "#{owner}.create!(#{field}: #{unknown})", as: owner, because: "Ruby::UnresolvedOverloading"
      end
    end

    # The reader declares the mapping's labels, the writer and the `enum`
    # call are the ones the mapping gives, and a pluck of the column reads
    # the labels. Lean holds that every stored value reads one of the
    # labels the reader declares or nil, and that each code reads back the
    # first label that has it.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        enums = model.fetch("enums")
        macros = enums.map do |enum|
          options = enum["default"] ? ", default: #{enum.fetch('default')}" : ""
          RBS::Parser.parse_method_type("(:#{enum.fetch('name')}, #{enum.fetch('definition')}#{options}) -> void").to_s
        end
        raise "Changed enum declaration contract" unless signatures.overloads(owner, "enum", kind: :singleton).sort == macros.sort
        enums.each { certify_enum(lean, signatures, owner, _1) }
      end
    end

    def self.certify_enum(lean, signatures, owner, enum)
      field = enum.fetch("name")
      raise "Invalid enum field" unless field.match?(/\A[a-z_][a-z_0-9]*\z/)
      read = signatures.overloads(owner, field, kind: :instance)
      raise "Ambiguous enum reader" unless read.one?
      labels = self.labels(RBS::Parser.parse_method_type(read.first).type.return_type)
      mapping = enum.fetch("mapping")
      raise "Changed enum labels" unless mapping.keys.sort == labels.sort
      writer = RBS::Parser.parse_method_type("(#{enum.fetch('write')}) -> void").to_s
      raise "Changed enum writer" unless signatures.overloads(owner, "#{field}=", kind: :instance) == [writer]
      pluck = RBS::Parser.parse_method_type("(:#{field}) -> ::Array[#{enum.fetch('read')}]").to_s
      raise "Changed enum pluck result" unless signatures.overloads("#{owner}::_Query", "pluck", kind: :instance).include?(pluck)
      values = mapping.values
      type = case enum.fetch("storage")
             when "integer" then "Int" if values.all?(Integer)
             when "string" then "String" if values.all? { _1.is_a?(String) }
             end
      raise "Unserializable enum literals" unless type
      code = ->(value) { type == "Int" ? "(#{value} : Int)" : lean.string(value) }
      pairs = lean.list(mapping.map { |label, value| lean.tuple(lean.string(label), code.(value)) })
      first = lean.list(mapping.to_a.uniq(&:last).map { |label, value| lean.tuple(lean.string(label), code.(value)) })
      typed = "(#{pairs} : MappingOf #{type})"
      names = lean.list(labels.map { lean.string(_1) })
      lean.state "∀ (value : #{type}), read value #{typed} = none ∨ ∃ k ∈ #{names}, read value #{typed} = some k",
        by: "fun value => covered _ _ (#{Contracts::Lean::DECIDED}) value", about: "#{owner}##{field} reads one of its labels or nil"
      lean.decide "readsBack", "(#{first} : MappingOf #{type})", typed, about: "#{owner}##{field} reads each code as its first label"
    end

    # The labels of a reader's type: nil and string literals only, so a
    # reader that lost its nil or reads another type fails the certificate.
    def self.labels(type)
      raise "Missing nil" unless type.is_a?(RBS::Types::Optional)
      alternatives = type.type.is_a?(RBS::Types::Union) ? type.type.types : [type.type]
      alternatives.map do |item|
        raise "Expected string" unless item.is_a?(RBS::Types::Literal) && item.literal.is_a?(String)
        item.literal
      end
    end
  end
end

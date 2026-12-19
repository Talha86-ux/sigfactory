# frozen_string_literal: true

# The contract of an attribute that a model declares with no column:
# `attribute :name, :integer` gives the record a reader and a writer of
# the name, which cast through the type of that name. README.md beside
# this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads the class body and the schema facts of each
# model. It loads no gem; virtual_attributes_conformance.rb declares such
# attributes on the bundle's own Active Record.

require_relative "../../../contract"
require "readers/schema"

module Contracts
  class VirtualAttributes < Contract
    about "A model's attribute of the integer, string, or boolean type that names no column: the record reads it as the type casts it, which may be nil, and writes it with a value of that type or nil."
    # It reads the columns and the associations of the sheet, which stand
    # at this place, and adds members only.
    after "model_members"

    stands_on "activemodel",
      "lib/active_model/attribute_registration.rb" => ["ActiveModel::AttributeRegistration::ClassMethods#attribute: type = resolve_type_name(type, **options) if type.is_a?(Symbol)"],
      "lib/active_model/attribute.rb" => ["ActiveModel::Attribute::FromUser#type_cast: type.cast(value)"],
      "lib/active_model/type/value.rb" => ["ActiveModel::Type::Value#cast: cast_value(value) unless value.nil?"],
      "lib/active_model/type/integer.rb" => ["ActiveModel::Type::Integer#cast_value: str.to_i rescue nil", "ActiveModel::Type::Integer#cast_value: value.to_i rescue nil"],
      "lib/active_model/type/string.rb" => ["ActiveModel::Type::String#cast_value: when ::String then ::String.new(value)", "ActiveModel::Type::String#cast_value: else value.to_s"],
      "lib/active_model/type/boolean.rb" => ['ActiveModel::Type::Boolean#cast_value: if value == ""', "ActiveModel::Type::Boolean#cast_value: !FALSE_VALUES.include?(value)"]
    stands_on "activerecord",
      "lib/active_record/attributes.rb" => ["ActiveRecord::Attributes::ClassMethods#resolve_type_name: Type.lookup(name, **options, adapter: Type.adapter_name_from(self))"]
    at_run_time "Type.lookup", assumed: "the type that the adapter registers under the name casts as Active Model's type of that name: MySQL's adapters register their own string type, which is Active Model's string type with other texts for true and false"
    at_run_time "FALSE_VALUES", assumed: "the set of false values is the one Active Model gives"
    # It declares an attribute of each kind on a table of its own, reads
    # and writes it, and hands over the kinds that cast as the contract
    # says and the names that a record answers before any attribute.
    observed_by "virtual_attributes_conformance"
    assumes "The class body declares the attribute once, and no other macro of the class body names it: a macro such as serialize or normalizes puts its own type around the attribute's",
      "A value written to an integer or string attribute has Ruby's own to_i and to_s: an object whose own to_i gives another class makes the reader give that class, and only code the checker does not type can write one"

    # The reader's type of each kind: the cast gives a value of the class,
    # or nil for nil and for a value it cannot read.
    KINDS = { "integer" => "::Integer?", "string" => "::String?", "boolean" => "bool?" }.freeze
    # The macros that change the type of an attribute, or define a method
    # of its name.
    OTHERS = %i[attribute alias_attribute enum serialize normalizes encrypts store store_accessor attr_reader attr_writer attr_accessor delegate].freeze

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      seen = page.observed
      kinds = KINDS.slice(*seen.fetch("kinds"))
      reserved = seen.fetch("reserved")
      rows = sheets.filter_map do |sheet|
        found = declared(sheet, kinds, reserved)
        sheet.member(:virtual_attributes, members(found, kinds), on: %i[model])
        { name: sheet.name, attributes: found } if found.any?
      end
      page.note(models: rows, kinds: kinds.keys)
    end

    # The class each written reader gives besides nil, as Lean names it.
    CLASSES = { "::Integer" => ".integer", "::String" => ".string", "bool" => ".boolean" }.freeze

    # Lean decides each typed attribute's kind against the reader the
    # signatures of the run write for it.
    def self.certify(lean, report, signatures)
      rows = report.fetch("models").flat_map do |row|
        row.fetch("attributes").map do |attribute|
          kind = attribute.fetch("kind")
          written = signatures.returns(row.fetch("name"), attribute.fetch("name")).to_s
          lean.tuple(KINDS.key?(kind) ? ".#{kind}" : ".other", CLASSES.fetch(written.delete_suffix("?"), ".other"))
        end
      end
      lean.decide "agrees", lean.list(rows), about: "Each attribute's reader is written as its kind's cast gives it: the kind's class or nil."
    end

    # The reader and the writer of the first attribute.
    def self.examples(probe, report)
      row = report.fetch("models").first or return
      owner = "::#{row.fetch('name')}"
      attribute = row.fetch("attributes").first
      name, type = attribute.fetch("name"), KINDS.fetch(attribute.fetch("kind"))
      probe.accepts "record.#{name}", record: owner, as: type
      probe.refuses "record.#{name}", record: owner, as: type.delete_suffix("?")
      probe.accepts "record.#{name} = nil", record: owner, as: "nil"
      wrong = attribute.fetch("kind") == "string" ? "1" : '"one"'
      probe.refuses "record.#{name} = #{wrong}", record: owner, because: "Ruby::ArgumentTypeMismatch"
    end

    class << self
      # The attributes the contract types on one model: a literal name
      # and a literal type of a kind the conformance saw, with no option
      # but a default; a name that is no column and no association, that
      # the class body does not define and names in no other macro, and
      # that a record does not answer already.
      def declared(sheet, kinds, reserved)
        model = sheet.model
        taken = reserved + (model.fetch(:columns) + model.fetch(:associations)).filter_map { _1[:name] } +
          sheet.instance_defs
        calls = sheet.calls.reject { _1.receiver || _1.block }
        named = ->(name) { calls.count { |call| OTHERS.include?(call.name) && names(call.arguments).include?(name) } }
        calls.filter_map do |call|
          row = declaration(call, kinds) or next
          name = row.fetch(:name)
          row unless named.(name) != 1 || taken.include?(name) || taken.include?("#{name}=")
        end
      end

      def members(rows, kinds)
        rows.map do |row|
          name, type = row.fetch(:name), kinds.fetch(row.fetch(:kind))
          "  def #{name}: () -> #{type}\n  def #{name}=: (#{type}) -> void\n"
        end.join
      end

      private

      # Every literal name in a macro's arguments, the ones inside its
      # options too: `store :data, accessors: [:label]` defines label.
      def names(node)
        return [] unless node
        own = Schema.literal(node)
        own ? [own] : node.compact_child_nodes.flat_map { names(_1) }
      end

      def declaration(call, kinds)
        return unless call.name == :attribute
        given = call.arguments&.arguments || []
        options = given.last.is_a?(Prism::KeywordHashNode) ? given.last : nil
        args = options ? given[0...-1] : given
        return unless args.size == 2 && args.last.is_a?(Prism::SymbolNode)
        return if options && options.elements.any? { !_1.is_a?(Prism::AssocNode) || Schema.literal(_1.key) != "default" }
        name, kind = Schema.literal(args.first), args.last.unescaped
        { name:, kind:, line: call.location.start_line } if name&.match?(Schema::IDENT) && kinds.key?(kind)
      end
    end
  end
end

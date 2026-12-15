# frozen_string_literal: true

# The contract of alias_attribute: a model's alias of a string or text
# column is a key of create!, where, and pluck with the column's types,
# and its reader and writer take and give what the column's do.
# README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the keys and the members on the sheets of the models
# (`page.models`), and the model query stage writes the sheets.
#
# Boundary: this file reads the class body and the schema facts of each
# model, and the keys that stand on its sheet. It loads no gem;
# attribute_aliases_conformance.rb runs the alias on the bundle's own
# Active Record.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"

module Contracts
  class AttributeAliases < Contract
    about "A model's alias_attribute of a string or text column: the alias is a key of create!, where, and pluck with the column's types, and its reader and writer are the column's."
    # The alias copies the types of its column, which stand on the sheet
    # at this place. The keys after it leave a name that an alias took.
    after "model_keys"

    stands_on "activerecord",
      "lib/active_record/attribute_methods.rb" => [
        "def alias_attribute(new_name, old_name)",
        "define_attribute_method_pattern(pattern, old_name, owner: code_generator, as: new_name, override: true)"
      ],
      "lib/active_record/relation/query_methods.rb" => [["model.attribute_aliases[key] || key", "attribute_aliases[key] || key"], "field = model.attribute_aliases[field] || field"]
    stands_on "activemodel",
      "lib/active_model/attribute_methods.rb" => [["self.attribute_aliases = attribute_aliases.merge(new_name => old_name)", "self.attribute_aliases = attribute_aliases.merge(new_name => old_name).freeze"]],
      "lib/active_model/attribute_assignment.rb" => ["public_send(setter, v)"]
    at_run_time "model.attribute_aliases", assumed: "the table holds the aliases that the model's class body declares: an alias that a mixin or a later call adds is not typed, and none is taken away"
    at_run_time "public_send(setter, v)", guarded: "the contract leaves out an alias whose name or writer the class body defines, or that Active Record's base class answers, so the writer that runs is the generated one"
    # It makes an alias on a table of its own, reads, writes, queries, and
    # plucks through it, and hands over the names that a record answers
    # before any alias.
    observed_by "attribute_aliases_conformance"
    assumes "Ordinary Active Record attribute methods and alias lookup",
      "Direct aliases of physical string or text columns without later overrides"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      reserved = page.observed.fetch("reserved")
      rows = sheets.filter_map do |sheet|
        found = declared(sheet, reserved)
        found.each do |row|
          column = row.fetch(:column)
          sheet.key(row.fetch(:name), write: sheet.write.fetch(column), where: sheet.where.fetch(column), pluck: sheet.pluck.fetch(column))
        end
        sheet.member(:aliases, members(found), on: %i[model])
        sheet.found(aliases: found)
        { name: sheet.name, aliases: found } if found.any?
      end
      page.note(models: rows)
    end

    # The use of the first alias: its reader and writer, a hash for
    # create!, and a query and a pluck by its name.
    def self.examples(probe, report)
      row = report.fetch("models").first or return
      owner = "::#{row.fetch('name')}"
      name = row.fetch("aliases").first.fetch("name")
      probe.accepts "record.#{name}", record: owner, as: "::String?"
      probe.accepts "record.#{name} = nil", record: owner, as: "nil"
      probe.refuses "record.#{name} = 1", record: owner, because: "Ruby::ArgumentTypeMismatch"
      probe.accepts "attributes = { #{name}: \"hello\" }", as: "#{owner}::create_attributes"
      probe.accepts "query.where(#{name}: \"hello\").pluck(:#{name})", query: "#{owner}::_Query", as: "::Array[::String?]"
      probe.refuses "query.where(#{name}: \"hello\").pluck(:#{name})", query: "#{owner}::_Query", as: "::Array[::Integer?]"
    end

    # For each alias, Lean decides that each use is written with the type
    # of the same use of the column, which is the key that Active Record
    # resolves the alias to.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        aliases = model.fetch("aliases")
        expected = aliases.map { "(:#{_1.fetch('name')}, :#{_1.fetch('column')}) -> void" }
        declared = signatures.overloads(owner, "alias_attribute", kind: :singleton)
        raise "#{owner}.alias_attribute is written as #{declared.inspect}" unless declared.sort == expected.sort
        aliases.each do |row|
          name, column = row.values_at("name", "column")
          uses(signatures, owner, [name, column]).each do |use, table|
            lean.decide "aliased", lean.list(table.map { |key, type| lean.tuple(lean.word(key), lean.string(type)) }), lean.word(name), lean.word(column),
              about: "#{model.fetch('name')}: #{use} by #{name} as by #{column}"
          end
        end
      end
    end

    class << self
      # The aliases the contract types of one model: one declaration of
      # the name, with two literal names, of a nullable string or text
      # column that nothing decodes, where the class body defines no
      # method of the alias's name and no record answers it already.
      def declared(sheet, reserved)
        model = sheet.model
        columns = model.fetch(:columns)
        physical = columns.filter_map do |column|
          column[:name] if %i[string text].include?(column[:kind]) && column[:type] == "::String?" && !column[:normalization] && !column[:codec]
        end
        ruby_aliases = sheet.statements.grep(Prism::AliasMethodNode).filter_map { PortableSchema.literal(_1.new_name) }
        blocked = model.fetch(:blocked) + reserved + (columns + model.fetch(:associations)).filter_map { _1[:name] } +
          sheet.instance_defs + ruby_aliases
        sheet.calls.filter_map { declaration(_1) }.group_by { _1.fetch(:name) }.values.filter_map do |entries|
          next unless entries.one?
          row = entries.first
          name, column = row.values_at(:name, :column)
          row unless blocked.include?(name) || blocked.include?("#{name}=") || !physical.include?(column)
        end
      end

      def members(rows)
        return "" if rows.empty?
        overloads = rows.map { "(:#{_1.fetch(:name)}, :#{_1.fetch(:column)}) -> void" }
        readers = rows.map do |row|
          name = row.fetch(:name)
          "  def #{name}: () -> ::String?\n  def #{name}=: (::String?) -> void\n"
        end.join
        "  def self.alias_attribute: #{overloads.join("\n    | ")}\n#{readers}"
      end

      private

      def declaration(call)
        return unless call.name == :alias_attribute && !call.receiver && !call.block
        args = call.arguments&.arguments
        return unless args&.size == 2
        name, column = args.map { PortableSchema.literal(_1) }
        { name:, column:, line: call.location.start_line } if name && column && name != column
      end

      # What the signatures say of each use of these keys of one model:
      # the reader, the hash of create!, the hash of where, and pluck. A
      # key that a use does not have is left out, and Lean refuses it.
      def uses(signatures, owner, keys)
        types = signatures.members(owner).grep(RBS::AST::Declarations::TypeAlias).to_h { [_1.name.to_s, _1.type] }
        fields = lambda do |name|
          record = types[name]
          record.respond_to?(:all_fields) ? record.all_fields.to_h { |key, (type, _)| [key.to_s, type.to_s] } : {}
        end
        plucked = signatures.overloads("#{owner}::_Query", "pluck", kind: :instance).filter_map do |overload|
          type = RBS::Parser.parse_method_type(overload).type
          key = type.required_positionals.first&.type
          [key.literal.to_s, type.return_type.to_s] if type.required_positionals.one? && type.rest_positionals.nil? && key.is_a?(RBS::Types::Literal)
        end.to_h
        tables = {
          "the reader" => keys.to_h { [_1, signatures.overloads(owner, _1, kind: :instance).join(" | ")] }.reject { _2.empty? },
          "create!" => fields.("create_attributes"), "where" => fields.("query_attributes"), "pluck" => plucked
        }
        tables.transform_values { |table| table.slice(*keys).to_a }
      end
    end
  end
end

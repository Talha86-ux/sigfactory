# frozen_string_literal: true

# The contract of model record factories: a model's zero-argument class
# method that binds `Model.create!` (with known fields) to a local,
# writes only known child `has_many` associations on that local, and
# returns that local returns an instance of the model. README.md beside
# this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the factory singleton methods on the sheets of the models
# (`page.models`), and the model query stage writes the sheets.
#
# Boundary: this file reads each model's class body, its write keys, and
# the safe child collections set on its sheet by the model query stage.
# It loads no gem; record_factories_conformance.rb runs a sample factory
# on the bundle's own Active Record.

require_relative "../../contract"
require_relative "../../../models/portable_schema"
require_relative "../../../values/portable_constants"

module Contracts
  class RecordFactories < Contract
    about "A model's zero-argument class method that binds Model.create! to a local, writes only known child associations on it, and returns that local: returns the model."
    # It reads the write keys and the safe child collections that stand on
    # each sheet when the members come.
    after "model_members"

    # It runs a sample factory that creates a record and a child
    # association, and one whose child write fails, on a table in memory.
    observed_by "record_factories_conformance"
    assumes "Ordinary Active Record create! and has_many collection create!",
      "No later override of the factory method, create!, or new",
      "The returned record does not establish that no outer transaction rolled back"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      rows = sheets.filter_map do |sheet|
        child_fields = sheet.facts.fetch(:factory_children)
        found = scan(sheet.klass, sheet.name, sheet.write.keys, child_fields)
        found.each { |row| sheet.member(:factories, "  def self.#{row.fetch(:name)}: () -> #{sheet.target}\n", on: %i[model]) }
        sheet.found(factories: found)
        { name: sheet.name, factories: found } if found.any?
      end
      page.note(models: rows)
    end

    # The first factory in use: its return type is the model, and another
    # return type is refused.
    def self.examples(probe, report)
      row = report.fetch("models").first or return
      owner = "::#{row.fetch('name')}"
      name = row.fetch("factories").first.fetch("name")
      probe.accepts "#{owner}.#{name}", as: owner
      probe.refuses "#{owner}.#{name}", as: "::Integer"
    end

    # For each model, Lean decides that every factory in the report is
    # written as a zero-argument singleton method returning the model.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        names = model.fetch("factories").map { _1.fetch("name") }
        written = names.filter_map do |name|
          overloads = signatures.overloads(owner, name, kind: :singleton)
          [name, overloads.join(" | ")] unless overloads.empty?
        end
        lean.decide "declared", lean.word(owner),
          lean.list(written.map { |name, type| lean.tuple(lean.word(name), lean.string(type)) }),
          lean.words(names),
          about: "#{model.fetch('name')}: each factory returns #{owner}"
      end
    end

    class << self
      def create_keys(call)
        return unless call.is_a?(Prism::CallNode) && call.name == :create! && call.receiver && !call.block && !call.safe_navigation?
        arguments = call.arguments&.arguments || []
        return [] if arguments.empty?
        return unless arguments.one? && arguments.first.is_a?(Prism::KeywordHashNode)
        keys = arguments.first.elements.map do |arg|
          next unless arg.is_a?(Prism::AssocNode)
          value = arg.value
          literal = PortableConstants.scalar(value)
          plain_call = value.is_a?(Prism::CallNode) && !value.receiver && !value.arguments && !value.block && !value.safe_navigation?
          PortableSchema.literal(arg.key) if literal || plain_call
        end
        keys if keys.none?(&:nil?) && keys.uniq == keys
      end

      def local?(node, binding)
        node.is_a?(Prism::LocalVariableReadNode) && node.name == binding && node.depth.zero?
      end

      def factory(definition, owner, fields, associations)
        return unless definition.receiver.is_a?(Prism::SelfNode) && !definition.parameters && PortableSchema::IDENT.match?(definition.name.to_s)
        return unless definition.body.is_a?(Prism::StatementsNode) && (2..3).cover?(definition.body.body.size)
        assignment, *effects, tail = definition.body.body
        return unless assignment.is_a?(Prism::LocalVariableWriteNode) && local?(tail, assignment.name)
        create = assignment.value
        keys = create_keys(create)
        return unless keys && create.receiver.slice.delete_prefix("::") == owner && (keys - fields).empty?
        children = effects.filter_map do |effect|
          child_keys = create_keys(effect)
          next unless child_keys
          receiver = effect.receiver
          next unless receiver.is_a?(Prism::CallNode) && !receiver.arguments && !receiver.block && !receiver.safe_navigation? &&
            local?(receiver.receiver, assignment.name)
          child_fields = associations[receiver.name.to_s]
          next unless child_fields && (child_keys - child_fields).empty?
          { association: receiver.name.to_s, keys: child_keys, line: effect.location.start_line }
        end
        return unless children.size == effects.size
        { name: definition.name.to_s, line: definition.location.start_line, keys:, children:, binding: assignment.name.to_s }
      end

      def scan(klass, owner, fields, associations)
        body = klass.body&.body || []
        owner_targets = body.grep(Prism::ClassNode) + body.grep(Prism::ModuleNode)
        return [] if owner_targets.any? { _1.constant_path.slice == owner } || body.grep(Prism::ConstantWriteNode).any? { _1.name.to_s == owner }
        definitions = body.grep(Prism::DefNode).select(&:receiver).group_by(&:name)
        return [] if definitions.key?(:create!) || definitions.key?(:new)
        definitions.values.filter_map do |rows|
          factory(rows.first, owner, fields, associations) if rows.one?
        end
      end
    end
  end
end

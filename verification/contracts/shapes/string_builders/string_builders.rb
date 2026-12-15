# frozen_string_literal: true

# The contract of model string builders: a model's zero-argument class
# method that builds a string from bounded character/integer ranges,
# `sample` on nonempty arrays, and `join` returns `::String`. README.md
# beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the builder singleton methods on the sheets of the models
# (`page.models`), and the model query stage writes the sheets.
#
# Boundary: this file reads each model's class body and writes no gem
# queries. It loads no gem; string_builders_conformance.rb runs the
# Lean model's cases on CRuby.

require_relative "../../contract"
require_relative "../../../models/portable_schema"

module Contracts
  class StringBuilders < Contract
    about "A model's zero-argument class method that builds a string from bounded character/integer ranges, sample on nonempty arrays, and join: returns String."
    # It puts singleton members on each model's sheet when the members come.
    after "model_members"

    # It runs the cases that the Lean model prints on CRuby: sampling
    # nonempty and empty character ranges, joining empty arrays, and
    # nested mapped joins.
    observed_by "string_builders_conformance"
    assumes "Ordinary Ruby core Range, Array#sample, and Array#join dispatch",
      "No later override of the builder method"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      rows = sheets.filter_map do |sheet|
        found = scan(sheet.klass)
        found.each { |builder| sheet.member(:string_builders, "  def self.#{builder.fetch(:name)}: () -> ::String\n", on: %i[model]) }
        sheet.found(string_builders: found)
        { name: sheet.name, string_builders: found } if found.any?
      end
      page.note(models: rows)
    end

    # The first string builder in use: its return type is ::String, and
    # another return type is refused.
    def self.examples(probe, report)
      row = report.fetch("models").first or return
      owner = "::#{row.fetch('name')}"
      name = row.fetch("string_builders").first.fetch("name")
      probe.accepts "#{owner}.#{name}", as: "::String"
      probe.refuses "#{owner}.#{name}", as: "::Integer"
    end

    # For each model, Lean decides that every builder in the report infers
    # String from its expression tree and is written as `() -> ::String`.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        builders = model.fetch("string_builders")
        written = builders.filter_map do |builder|
          name = builder.fetch("name")
          overloads = signatures.overloads(owner, name, kind: :singleton)
          [name, overloads.join(" | ")] unless overloads.empty?
        end
        entries = builders.map do |builder|
          lean.tuple(lean.word(builder.fetch("name")), string_build(builder.fetch("tree")))
        end
        lean.decide "declared",
          lean.list(written.map { |name, type| lean.tuple(lean.word(name), lean.string(type)) }),
          lean.list(entries),
          about: "#{model.fetch('name')}: each string builder infers and returns ::String"
      end
    end

    class << self
      def unparen(node)
        while node.is_a?(Prism::ParenthesesNode) && node.body.is_a?(Prism::StatementsNode) && node.body.body.one?
          node = node.body.body.first
        end
        node
      end

      def range_count(node, kind)
        range = unparen(node)
        return unless range.is_a?(Prism::RangeNode) && !range.exclude_end?
        lower, upper = range.left, range.right
        if kind == :alphabet
          return unless [lower, upper].all? { _1.is_a?(Prism::StringNode) && _1.unescaped.match?(/\A[a-z]\z/) }
          first, last = lower.unescaped.ord, upper.unescaped.ord
        else
          return unless [lower, upper].all? { _1.is_a?(Prism::IntegerNode) && _1.value.positive? }
          first, last = lower.value, upper.value
        end
        [last - first + 1, 0].max
      end

      def expression(node, locals)
        node = unparen(node)
        case node
        when Prism::StringNode then { type: :string, tree: ["literal"] }
        when Prism::LocalVariableReadNode then locals[node.name]
        when Prism::CallNode then operation(node, locals)
        end
      end

      def operation(node, locals)
        return unless node.receiver && !node.safe_navigation?
        args = node.arguments&.arguments || []
        if node.name == :map && args.empty? && node.block.is_a?(Prism::BlockNode) && !node.block.parameters
          count = range_count(node.receiver, :integer)
          statements = node.block.body
          return unless count && statements.is_a?(Prism::StatementsNode) && statements.body.one?
          value = expression(statements.body.first, locals)
          return { type: :array, count:, tree: ["mapped", count, value.fetch(:tree)] } if value && value.fetch(:type) == :string
        end
        return if node.block
        if node.name == :to_a && args.empty?
          count = range_count(node.receiver, :alphabet)
          return { type: :array, count:, tree: ["alphabet", count] } if count
        end
        input = expression(node.receiver, locals)
        return unless input && input.fetch(:type) == :array
        if node.name == :sample && args.empty? && input.fetch(:count).positive?
          { type: :string, tree: ["sample", input.fetch(:tree)] }
        elsif node.name == :join && (args.empty? || (args.one? && args.first.is_a?(Prism::StringNode)))
          { type: :string, tree: ["join", input.fetch(:tree)] }
        end
      end

      def scan(klass)
        methods = (klass.body&.body || []).grep(Prism::DefNode).select(&:receiver).group_by(&:name)
        methods.values.filter_map do |rows|
          next unless rows.one?
          method = rows.first
          next unless method.receiver.is_a?(Prism::SelfNode) && !method.parameters && PortableSchema::IDENT.match?(method.name.to_s)
          next unless method.body.is_a?(Prism::StatementsNode)
          *prefix, tail = method.body.body
          locals = {}
          valid = prefix.all? do |assignment|
            next false unless assignment.is_a?(Prism::LocalVariableWriteNode) && !locals.key?(assignment.name)
            locals[assignment.name] = expression(assignment.value, locals)
          end
          next unless valid
          value = expression(tail, locals)
          tree = value&.fetch(:tree)
          next unless value&.fetch(:type) == :string && tree.first == "join"
          { name: method.name.to_s, line: method.location.start_line, tree: }
        end
      end

      private

      def string_build(tree)
        case tree.first
        when "literal" then "StringBuild.literal"
        when "alphabet", "mapped"
          count = tree.fetch(1)
          raise "Invalid string builder cardinality" unless count.is_a?(Integer) && count >= 0
          child = " #{string_build(tree.fetch(2))}" if tree.first == "mapped"
          "(.#{tree.first} #{count}#{child})"
        when "sample", "join"
          "(.#{tree.first} #{string_build(tree.fetch(1))})"
        else raise "Unknown string builder expression"
        end
      end
    end
  end
end

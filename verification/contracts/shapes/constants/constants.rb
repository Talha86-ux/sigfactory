# frozen_string_literal: true

# The rule for a constant that a model's class body binds to a literal or
# to a frozen array or hash of one kind of literal: the constant is
# declared with that type. A constant that some code may bind again, or
# whose visibility may change, gets no type; one bound to a value no rule
# types, such as `10.minutes`, is declared untyped. README.md beside this
# file says why the rule holds.
#
# Boundary: this file reads the checked files and the models of the
# report, and writes signatures. It stands on no gem; its conformance runs
# the cases of the Lean model on CRuby.

require "prism"
require_relative "../../contract"
require_relative "../../../models/portable_schema"
# The literal types, which other stages read too.
require_relative "../../../values/portable_constants"

module Contracts
  class Constants < Contract
    about "A constant of a model bound to a literal, or to a frozen array or hash of one kind of literal, is declared with that type."
    after "scalars"

    # It runs the steps of the Lean model on a constant of CRuby: append,
    # edit in place, and rebind, on a frozen and an unfrozen array.
    observed_by "constants_conformance"
    assumes "ordinary literal and freeze behavior", "no dynamic namespace writes or monkey patches",
      "container contents have nominal element types, without fixed lengths or values"

    def self.frozen_container(node)
      return unless node.is_a?(Prism::CallNode) && node.name == :freeze &&
                    node.arguments.nil? && node.block.nil? && !node.safe_navigation?
      case value = node.receiver
      when Prism::ArrayNode
        element_types = value.elements.map { PortableConstants.scalar(_1) }.uniq
        "::Array[#{element_types.first}]" if element_types.one? && element_types.first
      when Prism::HashNode
        return unless value.elements.all? { _1.is_a?(Prism::AssocNode) }
        keys = value.elements.map { PortableConstants.scalar(_1.key) }.uniq
        values = value.elements.map { PortableConstants.scalar(_1.value) }.uniq
        "::Hash[#{keys.first}, #{values.first}]" if keys.one? && values.one? && keys.first && values.first
      end
    end

    # Names alone can overestimate collisions between unrelated namespaces.
    # This avoids trying to resolve indirect writes through class aliases.
    def self.changes(files)
      names = Hash.new(0)
      unknown = false
      files.each_value do |source|
        Prism.parse(source).value.breadth_first_search do |node|
          if node.type.to_s.match?(/\Aconstant(_path)?_.*(?:write|target)_node\z/)
            target = node.respond_to?(:target) ? node.target : node
            names[target.name] += 1 if target.respond_to?(:name)
          elsif node.is_a?(Prism::CallNode)
            args = node.arguments&.arguments || []
            method = node.name
            if %i[send __send__ public_send].include?(method) && args.first.is_a?(Prism::SymbolNode)
              method = args.first.unescaped.to_sym
              args = args.drop(1)
            end
            if %i[const_set remove_const autoload private_constant].include?(method)
              operands = method == :private_constant ? args : args.take(1)
              operands.each do |arg|
                if arg.is_a?(Prism::SymbolNode) || arg.is_a?(Prism::StringNode)
                  names[arg.unescaped.to_sym] += 1
                else
                  unknown = true
                end
              end
            end
          end
          false
        end
      end
      [names, unknown]
    end

    def self.write(page)
      names, unknown = changes(page.files)
      groups = PortableSchema.model_nodes(page.files, true)
      rows = []
      page.report.fetch(:models).each do |model|
        owner = model.fetch(:owner)
        next unless groups[owner].one?
        path, node = groups[owner].first
        next unless node.body.is_a?(Prism::StatementsNode)
        node.body.body.grep(Prism::ConstantWriteNode).each do |stmt|
          name = stmt.name
          next unless name.match?(/\A[A-Z][A-Za-z0-9_]*\z/)
          value = stmt.value
          type = PortableConstants.scalar(value) || frozen_container(value)
          reason = if unknown || names[name] != 1
                     "possible reassignment or visibility change"
                   elsif !type
                     "unsupported initializer"
                   end
          rows << { owner:, name:, path:, line: stmt.location.start_line, type: reason ? nil : type,
                    initializer: value.type, reason: }
          # A value no rule types, such as `10.minutes`, still names a
          # constant others read; it is declared untyped.
          page.add("::#{owner}::#{name}: #{reason ? 'untyped' : type}\n") unless reason && reason != "unsupported initializer"
        end
      end
      page.note(rows:)
    end

    def self.examples(probe, report)
      report.fetch("rows").select { _1["type"] }.each do |row|
        name = "::#{row.fetch('owner')}::#{row.fetch('name')}"
        probe.accepts name, as: row.fetch("type")
        probe.refuses "#{name}__MISSING", as: row.fetch("type"), because: "Ruby::UnknownConstant"
      end
    end
  end
end

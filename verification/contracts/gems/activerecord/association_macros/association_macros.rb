# frozen_string_literal: true

# The contract of the association macros a model's class body calls
# (`has_many`, `has_one`, `belongs_to`, `has_and_belongs_to_many`): a
# declaration that the association contract typed is written with its
# name, its scope lambda on the target's query, its options, and its
# block's extension; every other declaration of the same kind keeps the
# library's untyped call, whose scope lambda still reads the target's
# query where the call names its target plainly. README.md beside this
# file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads each sheet's association contracts (a fact
# the stage puts there, `association_contracts`), the class body's calls,
# and the report's models, to find the model a scope lambda runs on. It
# loads no gem; association_macros_conformance.rb runs the macros on the
# bundle's own Active Record.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"

module Contracts
  class AssociationMacros < Contract
    about "A model's has_many, has_one, belongs_to, and has_and_belongs_to_many take each typed declaration with its scope lambda on the target's query, its options, and its block's extension, and keep the library's untyped call for every other declaration."
    # It reads the association contracts and the class body, which stand
    # on each sheet when the members come.
    after "model_members"

    # It declares associations with a scope lambda, with options, and with
    # a block on tables of its own in memory.
    observed_by "association_macros_conformance"
    assumes "The association builders take the options the association contract recognized",
      "A class body declares its associations with literal names"

    KINDS = %i[has_many has_one belongs_to has_and_belongs_to_many].freeze

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      models = page.report.fetch(:models).to_h { [_1[:owner], _1] }
      queried = sheets.map(&:name)
      rows = sheets.filter_map do |sheet|
        grouped = sheet.facts.fetch(:association_contracts).group_by { _1[:kind] }
        # A kind no row types still gets the scope lambdas read, where
        # every declaration of that kind names itself with a literal.
        body_calls = sheet.calls.reject(&:receiver)
        KINDS.each do |kind|
          next if grouped.key?(kind)
          calls_of_kind = body_calls.select { _1.name == kind }
          next unless calls_of_kind.any? && calls_of_kind.all? { PortableSchema.literal(_1.arguments&.arguments&.first) }
          next unless calls_of_kind.any? { (scope = scope_target(_1, models)) && queried.include?(scope) }
          grouped[kind] = []
        end
        macros = grouped.map { |kind, associations| macro(sheet, kind, associations, models, queried) }.join
        sheet.member(:macros, macros, on: %i[model]) unless macros.empty?
        next if grouped.empty?
        { name: sheet.name,
          kinds: grouped.map do |kind, associations|
            { kind:, declared: associations.map { _1.slice(:name, :target, :options, :block_extension).merge(scoped: !!_1[:order]) } }
          end }
      end
      page.note(models: rows)
    end

    # One kind's overloads: a typed one for each declaration the
    # association contract typed, and an untyped one for each other.
    def self.macro(sheet, kind, associations, models, queried)
      signatures = associations.map do |edge|
        arguments = [":#{edge.fetch(:name)}"]
        if edge[:order]
          scope = "::#{edge.fetch(:target)}::_Query"
          arguments << "^() [self: #{scope}] -> #{scope}"
        end
        arguments << edge[:options] if edge[:options]
        block = " { () [self: singleton(::#{edge[:block_extension]})] -> void }" if edge[:block_extension]
        "(#{arguments.join(', ')})#{block} -> void"
      end
      # A declaration of the same kind that no contract types keeps the
      # library's untyped call, so the typed overloads do not refuse it.
      loose = sheet.calls.filter_map do |call|
        next unless call.name == kind && !call.receiver
        literal = PortableSchema.literal(call.arguments&.arguments&.first)
        ":#{literal}" if literal && associations.none? { _1[:name] == literal }
      end.uniq
      # Active Record runs a scope lambda on the target's relation, not on
      # the declaring class. Where the call names its target plainly and
      # the target has a query interface, the lambda reads that interface.
      scoped = sheet.calls.filter_map do |call|
        next unless call.name == kind && !call.receiver
        literal = PortableSchema.literal(call.arguments&.arguments&.first)
        next unless literal && loose.include?(":#{literal}")
        scope = scope_target(call, models)
        ":#{literal}" if scope && queried.include?(scope)
      end.uniq
      scoped.each do |key|
        call = sheet.calls.find { _1.name == kind && ":#{PortableSchema.literal(_1.arguments&.arguments&.first)}" == key }
        scope = scope_target(call, models)
        signatures << "(#{key}, ^() [self: ::#{scope}::_Query] -> untyped, **untyped) ?{ (*untyped) -> untyped } -> void"
      end
      signatures.concat(loose.map { "(#{_1}, *untyped, **untyped) ?{ (*untyped) -> untyped } -> void" })
      "  def self.#{kind}: #{signatures.join("\n    | ")}\n"
    end

    # The model a declaration's scope lambda runs on: the class_name it
    # names, else the source of a through, else the declared name, matched
    # to one model by its table for a collection and by its stem otherwise.
    # Nil when the second argument is not a lambda with no parameters, or
    # when no one model matches.
    def self.scope_target(call, models)
      arguments = call.arguments&.arguments || []
      lambda = arguments[1]
      return unless lambda.is_a?(Prism::LambdaNode) && lambda.parameters.nil?
      options = arguments[2].is_a?(Prism::KeywordHashNode) ? arguments[2].elements : []
      option = ->(key) do
        element = options.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == key }
        element&.value
      end
      return if options.any? { !_1.is_a?(Prism::AssocNode) }
      class_name = option.("class_name")
      if class_name
        return unless class_name.is_a?(Prism::StringNode)
        return models.key?(class_name.unescaped) ? class_name.unescaped : nil
      end
      return if option.("polymorphic")
      name = PortableSchema.literal(arguments.first)
      if option.("through")
        source = option.("source")
        return if source && !source.is_a?(Prism::SymbolNode)
        name = source ? source.unescaped : name
        matches = models.select { |_, model| model[:table] == name || model[:stem] == name }
      else
        collection = %i[has_many has_and_belongs_to_many].include?(call.name)
        matches = models.select { |_, model| (collection ? model[:table] : model[:stem]) == name }
      end
      matches.size == 1 ? matches.keys.first : nil
    end

    # For each model and kind, Lean decides that every typed declaration
    # is written with its name, scope, options, and block, and that every
    # written overload is one the rule writes, so no untyped overload
    # hides a typed one.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        model.fetch("kinds").each do |row|
          kind = row.fetch("kind")
          written = signatures.methods(owner, kind, kind: :singleton).flat_map(&:overloads).map { decode(lean, _1.method_type) }
          expected = row.fetch("declared").map do |entry|
            options = entry["options"] ? keywords(RBS::Parser.parse_method_type("(#{entry['options']}) -> void")) : []
            declared(lean, entry.fetch("name"), entry["scoped"] ? entry.fetch("target") : nil, options, entry["block_extension"])
          end
          lean.decide "macrosWritten", lean.list(written), lean.list(expected),
            about: "#{owner}.#{kind}: each typed declaration is written, and no untyped overload hides one"
        end
      end
    end

    LOOSE = /\A\(:(\w+), \*untyped, \*\*untyped\) \?\{ \(\*untyped\) -> untyped \} -> void\z/
    SCOPED = /\A\(:(\w+), \^\(\) \[self: ::((?:[A-Z]\w*)(?:::[A-Z]\w*)*)::_Query\] -> untyped, \*\*untyped\) \?\{ \(\*untyped\) -> untyped \} -> void\z/

    class << self
      private

      # One written overload, in the words of the model.
      def decode(lean, type)
        text = type.to_s
        return "(.loose #{lean.word(Regexp.last_match(1))})" if text.match(LOOSE)
        return "(.scoped #{lean.word(Regexp.last_match(1))} #{lean.word(Regexp.last_match(2))})" if text.match(SCOPED)
        function = type.type
        first, second, *more = function.required_positionals
        return ".other" unless first&.type.is_a?(RBS::Types::Literal) && first.type.literal.is_a?(Symbol) && more.empty? &&
          function.optional_positionals.empty? && !function.rest_positionals && function.optional_keywords.empty? &&
          !function.rest_keywords && function.return_type.to_s == "void" && type.type_params.empty? && (!type.block || type.block.required)
        scope = nil
        if second
          proc = second.type
          query = proc.is_a?(RBS::Types::Proc) && proc.self_type && proc.type.empty? && query_model(proc.self_type)
          return ".other" unless query && proc.type.return_type.to_s == proc.self_type.to_s && !proc.block
          scope = query
        end
        block = nil
        if type.block
          self_type = type.block.self_type
          return ".other" unless self_type.is_a?(RBS::Types::ClassSingleton) && type.block.type.empty? &&
            type.block.type.return_type.to_s == "void"
          block = self_type.name.to_s.delete_prefix("::")
        end
        "(.typed #{declared(lean, first.type.literal.to_s, scope, keywords(type), block)})"
      end

      # The model whose query an interface names: ::Parcel::_Query is Parcel.
      def query_model(type)
        name = type.to_s
        name.delete_prefix("::").delete_suffix("::_Query") if type.is_a?(RBS::Types::Interface) && name.end_with?("::_Query")
      end

      def keywords(type) = type.type.required_keywords.map { |key, param| [key.to_s, param.type.to_s] }

      def declared(lean, name, scope, options, block)
        "{ name := #{lean.word(name)}, scope := #{scope ? "some #{lean.word(scope)}" : 'none'}, " \
          "options := #{lean.list(options.map { |key, type| lean.tuple(lean.word(key), lean.string(type)) })}, " \
          "block := #{block ? "some #{lean.word(block)}" : 'none'} }"
      end
    end
  end
end

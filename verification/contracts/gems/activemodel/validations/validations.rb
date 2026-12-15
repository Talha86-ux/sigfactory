# frozen_string_literal: true

# The contract of the built-in validators: a model's `validates` of a
# nullable string column with presence, uniqueness, a literal maximum
# length, or a literal format gets one overload of `validates` for that
# column and those options, so a call with another column or another
# option is refused. README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the overloads on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads the class body and the schema facts of each
# model, the class bodies of the modules it includes, and the constants
# that the signatures before it declare. It loads no gem;
# validations_conformance.rb runs the validators on the bundle's own
# Active Model and Active Record.

require "prism"
require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../application/portable_includers"

module Contracts
  class Validations < Contract
    about "A model's validates of a nullable string column with presence, uniqueness, a literal maximum length, or a literal format: one overload of validates for that column and those options."
    # It reads the columns of each model, which stand on the sheet when
    # the members come.
    after "model_members"

    at_run_time "_validates_default_keys and validator constants", assumed: "The model resolves each supported validator name to the built-in validator and keeps the standard option keys."
    at_run_time "validator options", assumed: "The validators use the declared options without custom conditions or messages."
    at_run_time "LengthValidator::CHECKS", assumed: "Each length option still names the comparison for its bound."
    at_run_time "LengthValidator::RESERVED_OPTIONS and LengthValidator::MESSAGES", free: "These choose the error details. The contract does not type the message text."
    at_run_time "record.errors, persisted? and id_in_database", assumed: "Validation adds errors to this record and uniqueness excludes its own stored row when it has one."
    at_run_time "finder_class.primary_key, scope and existing rows", free: "They can change whether another row matches. A declaration does not guarantee a unique value."

    stands_on "activemodel",
      "lib/active_model/validations/validates.rb" => ["def validates(*attributes)",
        # Rails 8.2 merges conditions instead of replacing them; the
        # contract takes no condition option.
        ["validates_with(validator, defaults.merge(_parse_validates_options(options)))",
          "validates_with(validator, _merge_validates_options(defaults, _parse_validates_options(options)))"]],
      "lib/active_model/validations/length.rb" => ["def validate_each(record, attribute, value)"],
      "lib/active_model/validations/format.rb" => ["regexp = resolve_value(record, options[:with])"],
      "lib/active_model/validations/presence.rb" => ["record.errors.add(attr_name, :blank, **options) if value.blank?"]
    # Rails 8.2 picks the existing id where there is a primary key; a
    # record is still invalid exactly when one exists.
    stands_on "activerecord",
      "lib/active_record/validations/uniqueness.rb" => [["if relation.exists?",
        "existing = primary_key.present? ? relation.pick(primary_key) : relation.exists?"]]
    # It runs each validator on a table of its own, with a value that
    # passes and one that each validator refuses.
    observed_by "validations_conformance"
    assumes "Built-in validators without conditions or custom messages",
      "A validated string column keeps its schema type"

    # The options the contract types, and how each is written.
    OPTIONS = {
      "presence" => "presence: true", "uniqueness" => "uniqueness: true",
      "length" => "length: { maximum: ::Integer }", "format" => "format: { with: ::Regexp }"
    }.freeze

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      # The conformance ran each validator on this lock.
      page.observed
      regexps = RBS::Parser.parse_signature(page.text).last.grep(RBS::AST::Declarations::Constant)
        .select { _1.type.to_s == "::Regexp" }.map { _1.name.to_s }
      rows = sheets.filter_map do |sheet|
        next if sheet.overridden.include?(:validates)
        target = sheet.target
        strings = sheet.model.fetch(:columns).filter_map { _1.fetch(:name) if _1[:type] == "::String?" }
        local = regexps.filter_map { _1.delete_prefix("#{target}::") if _1.start_with?("#{target}::") }
        found = scan(sheet.klass, strings, local, included_calls(page.files, sheet.name, sheet.klass))
        sheet.member(:validations, members(found), on: %i[model])
        sheet.found(validations: found)
        { name: sheet.name, validations: found } if found.any?
      end
      page.note(models: rows)
    end

    # The first validation in use: the call as the class body wrote it,
    # and the same options on a column the model does not validate.
    def self.examples(probe, report)
      model = report.fetch("models").first or return
      owner = "::#{model.fetch('name')}"
      row = model.fetch("validations").first
      samples = { "presence" => "true", "uniqueness" => "true", "length" => "{ maximum: 4 }", "format" => "{ with: /a/ }" }
      args = row.fetch("options").map { "#{_1}: #{samples.fetch(_1)}" }.join(", ")
      # The checker tells the argument it refuses where one overload takes
      # these options, and finds no overload where several do.
      overloads = model.fetch("validations").select { _1.fetch("options") == row.fetch("options") }.map { method_type(_1) }.uniq.size
      probe.accepts "#{owner}.validates(:#{row.fetch('field')}, #{args})", as: "void"
      probe.refuses "#{owner}.validates(:sigfactory_unknown_field, #{args})",
        because: overloads == 1 ? "Ruby::ArgumentTypeMismatch" : "Ruby::UnresolvedOverloading"
    end

    # For each model, Lean decides that the overloads of `validates` are
    # the validations of the report, each on a column the signatures read
    # as a nullable string, with options the validators run.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        owner = "::#{model.fetch('name')}"
        written = signatures.overloads(owner, "validates", kind: :singleton).map { decoded(_1) }
        rows = model.fetch("validations").map { [_1.fetch("field"), _1.fetch("options")] }
        readers = (written.map(&:first) + rows.map(&:first)).uniq.map do |field|
          # A reader with no parameter is written as its type; any other
          # overload keeps its text, and Lean refuses it.
          [field, signatures.overloads(owner, field, kind: :instance).map { _1.delete_prefix("() -> ") }.join(" | ").then { _1.empty? ? "none" : _1 }]
        end
        pairs = ->(list) { lean.list(list.map { |field, options| lean.tuple(lean.word(field), lean.words(options)) }) }
        lean.decide "validated", pairs.(written), pairs.(rows),
          lean.list(readers.map { |field, type| lean.tuple(lean.word(field), lean.string(type)) }),
          about: "#{model.fetch('name')}: the overloads of validates are its validations"
      end
    end

    class << self
      # The validations of one class body and of the `included do` of the
      # modules it includes: all of them, or none when one is not a call
      # the contract types.
      def scan(klass, fields, regexps, extra = [])
        calls = (klass.body&.body || []).grep(Prism::CallNode).select { _1.name == :validates && !_1.receiver } + extra
        rows = calls.filter_map do |call|
          args = call.arguments&.arguments
          next unless args&.size == 2 && !call.block && args.first.is_a?(Prism::SymbolNode) && args.last.is_a?(Prism::KeywordHashNode)
          field = PortableSchema.literal(args.first)
          next unless fields.include?(field)
          options = args.last.elements.map { option(_1, regexps) }
          next unless options.any? && options.none?(&:nil?) && options.uniq == options
          { field:, options:, line: call.location.start_line }
        end
        rows.size == calls.size ? rows : []
      end

      # The validates calls in the `included do` blocks of the modules a
      # class includes by name: Active Support runs those on the class, so
      # they are the class's calls too.
      def included_calls(files, name, klass)
        included = PortableIncluders.included_names(name, klass)
        calls = []
        files.each do |path, text|
          next unless path.end_with?(".rb")
          walk = lambda do |node, nesting|
            case node
            when Prism::ModuleNode, Prism::ClassNode
              inner = [*nesting, node.constant_path.slice]
              if node.is_a?(Prism::ModuleNode) && included.include?(inner.join("::"))
                (node.body&.body || []).grep(Prism::CallNode).select { _1.name == :included && !_1.receiver && _1.block.is_a?(Prism::BlockNode) }
                  .each { |hook| calls.concat((hook.block.body&.body || []).grep(Prism::CallNode).select { _1.name == :validates && !_1.receiver }) }
              end
              node.body&.compact_child_nodes&.each { walk.(_1, inner) }
            else
              node.compact_child_nodes.each { walk.(_1, nesting) }
            end
          end
          walk.(Prism.parse(text).value, [])
        end
        calls
      end

      def method_type(row)
        options = row.fetch("options").map { OPTIONS.fetch(_1) { |option| raise "Unsupported validator #{option}" } }
        "(:#{row.fetch('field')}, #{options.join(', ')}) -> void"
      end

      def members(rows)
        return "" if rows.empty?
        types = rows.map { method_type(_1.transform_keys(&:to_s)) }.uniq
        "  def self.validates: #{types.join("\n    | ")}\n"
      end

      private

      def option(node, regexps)
        return unless node.is_a?(Prism::AssocNode)
        key = PortableSchema.literal(node.key)
        value = node.value
        return key if %w[presence uniqueness].include?(key) && value.is_a?(Prism::TrueNode)
        return unless value.is_a?(Prism::HashNode) && value.elements.one?
        entry = value.elements.first
        return unless entry.is_a?(Prism::AssocNode)
        selector = PortableSchema.literal(entry.key)
        argument = entry.value
        case [key, selector]
        when ["length", "maximum"]
          key if argument.is_a?(Prism::IntegerNode) && argument.value >= 0
        when ["format", "with"]
          key if argument.is_a?(Prism::RegularExpressionNode) ||
            (argument.is_a?(Prism::ConstantReadNode) && regexps.include?(argument.name.to_s))
        end
      end

      # The column and the options of one written overload, by the name
      # each option has in the class body. An option written another way
      # keeps its text, and Lean refuses it.
      def decoded(overload)
        type = RBS::Parser.parse_method_type(overload).type
        field = type.required_positionals.first&.type
        field = field.is_a?(RBS::Types::Literal) ? field.literal.to_s : field.to_s
        options = type.required_keywords.map do |name, param|
          option = name.to_s
          OPTIONS[option] == "#{option}: #{param.type}" ? option : "#{option}: #{param.type}"
        end
        [field, options]
      end
    end
  end
end

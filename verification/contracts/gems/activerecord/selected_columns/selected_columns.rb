# frozen_string_literal: true

# The contract of select and reselect with the model's own columns: on
# the class, on a relation, and on a collection, select(:a, :b) gives a
# relation of the model, and select with a block and no field gives an
# Array of the model's records. reselect with columns gives a relation
# of the model too. README.md beside this file says what it stands on.
#
# The records of such a relation are still the model's: a reader of a
# column that was not selected raises ActiveModel::MissingAttributeError,
# and the type does not refuse that call. README.md names it as a hole.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the select and reselect members on the sheets of the models
# (`page.models`), and the model query stage writes the sheets. Every
# other form (a String, a Hash, an Arel node, a name that is not a
# column) keeps an untyped arm.
#
# Boundary: this file reads each model's schema columns and what its
# class body defines. It loads no gem; selected_columns_conformance.rb
# selects on the bundle's own Active Record.

require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../queries/portable_model_queries"

module Contracts
  class SelectedColumns < Contract
    about "select and reselect with the model's own columns on the class, a relation, or a collection give a relation of the model; select with a block gives an Array of its records."
    # The sheets have their columns at this place, and the families after
    # it write the members.
    after "model_members"

    stands_on "activerecord",
      "lib/active_record/relation/query_methods.rb" => [
        "ActiveRecord::QueryMethods#select: return super()",
        "ActiveRecord::QueryMethods#select: spawn._select!(*fields)",
        "ActiveRecord::QueryMethods#_select!: self.select_values |= fields",
        "ActiveRecord::QueryMethods#reselect: spawn.reselect!(*args)",
        "ActiveRecord::QueryMethods#reselect!: self.select_values = args"
      ]
    at_run_time "spawn", assumed: "a relation spawns a relation of the same model, also on a collection, whose select the collection proxy does not hand to its scope"
    at_run_time "records", assumed: "the block form iterates the records of the relation or of the loaded collection, each a record of the model"
    # It selects on tables of its own through the class, a where, and a
    # collection, with columns and with a block, and hands over the forms
    # that gave what the members say.
    observed_by "selected_columns_conformance"
    assumes "The model's class body does not define select or reselect, and no module it extends does",
      "A record of a relation that selected some columns raises ActiveModel::MissingAttributeError on a reader of another column: the type does not refuse that call"

    # The forms the conformance tries, by the name it hands them over by.
    FORMS = %w[class relation collection block].freeze

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      seen = page.observed.fetch("forms")
      return unless FORMS.all? { seen.include?(_1) }
      rows = sheets.filter_map do |sheet|
        columns = sheet.model.fetch(:columns).map { _1.fetch(:name).to_s }.select { _1.match?(PortableSchema::IDENT) }
        next if columns.empty?
        text = members(sheet.target, columns)
        written_on_class = !sheet.overridden.intersect?(%i[select reselect])
        sheet.member(:select, PortableModelQueries.on_class(text), on: %i[model]) if written_on_class
        sheet.member(:select, text, on: %i[relation])
        # A collection answers reselect untyped where the model query
        # conformance saw it give a relation; only select is typed there.
        # The stage writes a collection only for a model it found one of.
        collection = sheet.facts[:collection] == true
        sheet.member(:select, select(sheet.target, columns), on: %i[collection]) if collection
        { name: sheet.name, columns:, class: written_on_class, collection: }
      end
      page.note(models: rows)
    end

    class << self
      def union(columns) = columns.size == 1 ? ":#{columns.first}" : "(#{columns.map { ":#{_1}" }.join(' | ')})"

      def select(target, columns)
        column = union(columns)
        "  def select: (#{column}, *#{column}) -> #{target}::_Query\n" \
          "    | () { (#{target}) -> boolish } -> ::Array[#{target}]\n" \
          "    | (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped\n"
      end

      def members(target, columns)
        column = union(columns)
        select(target, columns) +
          "  def reselect: (#{column}, *#{column}) -> #{target}::_Query\n" \
          "    | (*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped\n"
      end
    end

    # For each model and each declaration that got the members, Lean
    # decides that select has an arm of the model's columns giving its
    # relation and an arm of a block giving an Array of its records, and
    # that reselect has the arm of the columns.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        name = model.fetch("name")
        target = "::#{name}"
        owners = [[target, :singleton]].select { model.fetch("class") } + [["#{target}::_Query", :instance]] +
          [["#{target}::_Rows", :instance]].select { model.fetch("collection") }
        owners.each do |owner, kind|
          checked = owner.end_with?("::_Rows") ? %w[select] : %w[select reselect]
          checked.each do |method|
            arms = signatures.methods(owner, method, kind:).flat_map(&:overloads).map { arm(lean, _1.method_type) }
            lean.decide method == "select" ? "selects" : "reselects",
              lean.word(target), lean.words(model.fetch("columns")), lean.list(arms),
              about: "#{owner}#{kind == :singleton ? '.' : '#'}#{method}: the model's columns give its relation"
          end
        end
      end
    end

    class << self
      # One overload as the model's checker reads it: the types each
      # required positional and the rest take, as the words of a union
      # of symbols or the printed type, the type the block's one
      # parameter takes, and the return.
      def arm(lean, method_type)
        type = method_type.type
        words = lambda do |param|
          alternatives = param.type.is_a?(RBS::Types::Union) ? param.type.types : [param.type]
          alternatives.map(&:to_s)
        end
        block = method_type.block&.type
        block_param = block && block.required_positionals.one? && block.rest_positionals.nil? ? block.required_positionals.first.type.to_s : ""
        lean.record(
          required: lean.list(type.required_positionals.map { |param| lean.list(words.(param).map { lean.string(_1) }) }),
          rest: type.rest_positionals ? "some #{lean.list(words.(type.rest_positionals).map { lean.string(_1) })}" : "none",
          block: block ? "some #{lean.string(block_param)}" : "none",
          returns: lean.string(type.return_type.to_s)
        )
      end
    end
  end
end

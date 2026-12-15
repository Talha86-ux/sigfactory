# frozen_string_literal: true

# The contract of a relation as the value of a where key: Active Record
# reads it as a subquery, `key IN (SELECT ...)`, on a column key and on
# a belongs_to key, and a relation that selects nothing selects its
# model's primary key. README.md beside this file says what it stands on.
#
# It is a contract of the model queries: it writes one interface,
# `::ActiveRecord::_Subquery`, and puts the rest on the sheets. Every
# key of where and where.not takes the interface (`where_relation`), and
# the relations of a model with the implicit id column (its `_Query`, its
# `_Rows`, and its relation after a left join) meet it through `arel`, a
# method only a relation has. The relation of a model with another
# primary key, or with none, does not meet it: with no select, Active
# Record raises or writes a select of no column for it.
#
# Boundary: this file reads each model's schema columns and what its
# class body says of its primary key. It loads no gem;
# subqueries_conformance.rb runs the subqueries on the bundle's own
# Active Record.

require_relative "../../../contract"

module Contracts
  class Subqueries < Contract
    about "A relation is a value of any where key, column or belongs_to, and is read as a subquery; a relation of a model with the implicit id needs no select."
    # It names the type before the families after this place write where.
    after "model_keys"

    stands_on "activerecord",
      "lib/active_record/relation/predicate_builder.rb" => ["ActiveRecord::PredicateBuilder#initialize: register_handler(Relation, RelationHandler.new)"],
      "lib/active_record/relation/predicate_builder/relation_handler.rb" => [
        "ActiveRecord::PredicateBuilder::RelationHandler#call: value = value.select(value.table[model.primary_key])",
        "ActiveRecord::PredicateBuilder::RelationHandler#call: attribute.in(value.arel)"
      ],
      "lib/active_record/relation/predicate_builder/association_query_value.rb" => [
        "ActiveRecord::PredicateBuilder::AssociationQueryValue#ids: relation = relation.select(primary_key) if select_clause?"
      ],
      "lib/active_record/relation/query_methods.rb" => ["ActiveRecord::QueryMethods#arel: @arel ||= build_arel(aliases)"]
    at_run_time "primary_key", assumed: "a model whose table has the implicit id column and whose class body does not set the primary key keeps id as its primary key"
    at_run_time "handlers", assumed: "no code registers another handler for a relation on the predicate builder"
    # It runs where with a relation as the value of a column key and of a
    # belongs_to key, with a select and with none, and of a model with no
    # primary key, and hands over what held.
    observed_by "subqueries_conformance"
    assumes "No code registers another predicate handler for a relation",
      "A model whose table has the implicit id column does not set another primary key outside its class body"

    # The interface every key takes, and that a relation meets.
    SUBQUERY = "::ActiveRecord::_Subquery"
    # Relation#arel takes the aliases of a join, and its value is an Arel
    # select manager, which no signature the pipeline reads declares.
    MARKER = "  def arel: (?untyped) -> untyped\n"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      seen = page.observed.fetch("held")
      return unless %w[column association primary_key].all? { seen.include?(_1) }
      rows = sheets.map do |sheet|
        sheet.found(where_relation: SUBQUERY)
        keyed = keyed?(sheet)
        sheet.member(:subquery, MARKER, on: %i[relation collection left]) if keyed
        { name: sheet.name, subquery: keyed }
      end
      page.add("interface #{SUBQUERY}\n#{MARKER}end\n")
      page.note(models: rows)
    end

    class << self
      # Whether the model's primary key is the implicit id: its table has
      # the id column create_table adds, and its class body does not set
      # the primary key.
      def keyed?(sheet)
        implicit = sheet.model.fetch(:columns).any? { _1[:name].to_s == "id" && _1[:implicit] }
        assigned = sheet.calls.any? { _1.name == :primary_key= } || sheet.overridden.include?(:primary_key)
        implicit && !assigned
      end
    end

    # For each model, Lean decides that every key of query_attributes
    # takes the subquery type, and that the relation of a model with the
    # implicit id declares the marker. The relation of any other model may
    # still get an untyped arel from the library surface where the code
    # calls it; README.md names that.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        target = "::#{model.fetch('name')}"
        arms = keys(signatures, target).map { |key, types| lean.tuple(lean.word(key), lean.list(types.map { lean.string(_1) })) }
        marker = signatures.overloads("#{target}::_Query", "arel", kind: :instance)
        lean.decide "certified",
          lean.string(SUBQUERY), lean.list(arms), model.fetch("subquery").to_s, lean.list(marker.map { lean.string(_1) }),
          about: "#{target}: every where key takes a relation#{', and its relation is one' if model.fetch('subquery')}"
      end
    end

    class << self
      # Each key of the model's query_attributes with the alternatives of
      # its type, as RBS prints them.
      def keys(signatures, target)
        written = signatures.members(target).grep(RBS::AST::Declarations::TypeAlias).find { _1.name.to_s == "query_attributes" }
        return [] unless written&.type.is_a?(RBS::Types::Record)
        fields(written.type, "")
      end

      # A table key holds a record of that table's keys, so its keys are
      # checked under the table's name. An untyped key already takes a
      # relation, so it is not a key the arm has to reach.
      def fields(record, prefix)
        record.all_fields.flat_map do |key, (type, _)|
          name = "#{prefix}#{key}"
          next fields(type, "#{name}.") if type.is_a?(RBS::Types::Record)
          next [] if type.is_a?(RBS::Types::Bases::Any)
          [[name, type.is_a?(RBS::Types::Union) ? type.types.map(&:to_s) : [type.to_s]]]
        end
      end
    end
  end
end

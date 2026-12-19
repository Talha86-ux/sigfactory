# frozen_string_literal: true

# The contract of relation iteration: `each` on a model's relation and on
# its collection yields the model's records and returns them as an
# array, and without a block gives an enumerator of them. README.md
# beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads the name of each model and nothing else of
# the application. It loads no gem; relation_iteration_conformance.rb
# runs `each` on the bundle's own Active Record.

require "rbs"
require_relative "../../../contract"

module Contracts
  class RelationIteration < Contract
    about "each on a model's relation, association relation, and collection: with a block it yields the model's records and returns them as an array, and without one it gives an enumerator of them."
    # It needs only the model's name, and puts its members on every sheet.
    after "model_members"

    stands_on "activerecord",
      "lib/active_record/relation/delegation.rb" => ["delegate :to_xml, :encode_with, :length, :each, :join, :intersect?,",
        ":shuffle, :split, :slice, :index, :rindex, to: :records"],
      "lib/active_record/relation.rb" => ["ActiveRecord::Relation#records: @records",
        "ActiveRecord::Relation#load: @records = exec_queries(&block)",
        "ActiveRecord::Relation#exec_queries: records = instantiate_records(rows, &block)",
        "ActiveRecord::Relation#instantiate_records: model._load_from_sql(rows, &block).freeze"],
      "lib/active_record/association_relation.rb" => ["ActiveRecord::AssociationRelation#exec_queries: super do |record|"],
      "lib/active_record/associations/collection_proxy.rb" => ["class CollectionProxy < Relation",
        "ActiveRecord::Associations::CollectionProxy#records: load_target",
        "ActiveRecord::Associations::CollectionProxy#load_target: @association.load_target"],
      "lib/active_record/associations/collection_association.rb" => [
        "ActiveRecord::Associations::CollectionAssociation#load_target: @target = merge_target_lists(find_target, target)"]
    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["Module#delegate: def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]

    # Both classes delegate to records, but a collection loads its
    # association target instead of the relation's query result.
    EACH = <<~RUBY.strip
      delegate :to_xml, :encode_with, :length, :each, :join, :intersect?,
                   :[], :&, :|, :+, :-, :sample, :reverse, :rotate, :compact, :in_groups, :in_groups_of,
                   :to_sentence, :to_fs, :to_formatted_s, :as_json,
                   :shuffle, :split, :slice, :index, :rindex, to: :records
    RUBY
    TYPE = "() { (::%{model}) -> void } -> ::Array[::%{model}] | () -> ::Enumerator[::%{model}, ::Array[::%{model}]]"
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze
    gives "%{model}::ActiveRecord_Relation#each", TYPE, defined_by: EACH, shape: "(*untyped, **untyped)",
      expands: "models", answered_by: "ActiveRecord::Delegation",
      by: [*DELEGATE, "ActiveRecord::Relation#records", "ActiveRecord::Relation#load",
        "ActiveRecord::Relation#exec_queries", "ActiveRecord::Relation#instantiate_records"]
    # A query through an association is an association relation, whose
    # exec_queries gives what the relation's gives.
    gives "%{model}::ActiveRecord_AssociationRelation#each", TYPE, defined_by: EACH, shape: "(*untyped, **untyped)",
      expands: "models", answered_by: "ActiveRecord::Delegation",
      by: [*DELEGATE, "ActiveRecord::Relation#records", "ActiveRecord::Relation#load", "ActiveRecord::AssociationRelation#exec_queries",
        "ActiveRecord::Relation#exec_queries", "ActiveRecord::Relation#instantiate_records"]
    gives "%{model}::ActiveRecord_Associations_CollectionProxy#each", TYPE, defined_by: EACH, shape: "(*untyped, **untyped)",
      expands: "models", answered_by: "ActiveRecord::Delegation",
      by: [*DELEGATE, "ActiveRecord::Associations::CollectionProxy#records", "ActiveRecord::Associations::CollectionProxy#load_target",
        "ActiveRecord::Associations::CollectionAssociation#load_target"]
    at_run_time "the rows that records loads", free: "each yields and returns whatever rows records loaded, and the types name only the model's class, which each loaded record is an instance of"
    # It iterates a relation, an empty one, and a collection on tables of
    # its own, with a block and without one.
    observed_by "relation_iteration_conformance"
    assumes "Ordinary Active Record relation delegation and record loading"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      # The conformance saw each of these iterate its records.
      page.observed
      rows = sheets.map do |sheet|
        target = sheet.target
        sheet.member(:each, "  def each: () { (#{target}) -> void } -> ::Array[#{target}]\n" \
          "          | () -> ::Enumerator[#{target}, ::Array[#{target}]]\n", on: %i[collection relation])
        { name: sheet.name, collection: !!sheet.facts[:collection] }
      end
      page.note(models: rows)
    end

    # A model's rows, its collection where it has one: iterated with a
    # block they are the array of its records, and without one an
    # enumerator of them. A block that takes the record for an integer is
    # refused.
    def self.examples(probe, report)
      models = report.fetch("models")
      model = models.find { _1.fetch("collection") } || models.first or return
      target = "::#{model.fetch('name')}"
      rows = "#{target}::#{model.fetch('collection') ? '_Rows' : '_Query'}"
      probe.accepts "rows.each { |row| row }", rows:, as: "::Array[#{target}]"
      probe.accepts "rows.each", rows:, as: "::Enumerator[#{target}, ::Array[#{target}]]"
      probe.refuses "rows.each { |row| Integer.sqrt(row) }", rows:, because: "Ruby::ArgumentTypeMismatch"
    end

    # For each model, Lean decides that the overloads of each on its
    # relation, and on its collection where it has one, are the ones
    # iteration gives: the block takes the model's record and the result
    # is the array of them, or with no block the enumerator of them.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        name = model.fetch("name")
        declarations = ["_Query", *("_Rows" if model.fetch("collection"))]
        declarations.each do |declaration|
          written = signatures.overloads("::#{name}::#{declaration}", "each", kind: :instance).map { decoded(_1, lean) }
          lean.decide "iterates", lean.word("::#{name}"), lean.list(written),
            about: "#{name}::#{declaration}: each yields the records and returns them"
        end
      end
    end

    class << self
      # One written overload, as the block's parameter and the result. A
      # type written another way keeps its text, and Lean refuses it.
      def decoded(overload, lean)
        type = RBS::Parser.parse_method_type(overload)
        block = type.block
        parameter = block&.type&.required_positionals&.first&.type
        element = if block.nil? then "none"
                  elsif block.required && parameter && block.type.param_to_s == parameter.to_s && block.type.return_to_s == "void"
                    "(some #{lean.string(parameter.to_s)})"
                  else
                    "(some #{lean.string("{ (#{block.type.param_to_s}) -> #{block.type.return_to_s} }")})"
                  end
        lean.tuple(element, result(type.type.return_type, lean))
      end

      private

      def result(type, lean)
        if type.is_a?(RBS::Types::ClassInstance) && type.name.to_s == "::Array" && type.args.one?
          "(.array #{lean.string(type.args.first.to_s)})"
        elsif type.is_a?(RBS::Types::ClassInstance) && type.name.to_s == "::Enumerator" && type.args.size == 2 &&
              type.args.last.is_a?(RBS::Types::ClassInstance) && type.args.last.name.to_s == "::Array" && type.args.last.args.one?
          "(.enumerator #{lean.string(type.args.first.to_s)} #{lean.string(type.args.last.args.first.to_s)})"
        else
          "(.other #{lean.string(type.to_s)})"
        end
      end
    end
  end
end

# frozen_string_literal: true

# The contract of batch iteration: find_each and find_in_batches on a
# model, its relation, and its collection yield the model's records, one
# by one or as arrays, and return nil; without a block each gives an
# enumerator of what the block would take. README.md beside this file
# says what it stands on.
#
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets. It also gives the types to
# the gem, for the relation class and the collection class Active Record
# makes for each model, which answer with the defs of
# ActiveRecord::Batches, and for the model's own object, which answers
# with the delegate line of ActiveRecord::Querying.
#
# Boundary: this file reads the name of each model and nothing else of
# the application. It loads no gem; relation_batches_conformance.rb runs
# the batches on the bundle's own Active Record.

require "rbs"
require_relative "../../../contract"

module Contracts
  class RelationBatches < Contract
    about "find_each and find_in_batches on a model, its relation, and its collection: with a block they yield the model's records, " \
          "one by one or as arrays, and return nil, and without one they give an enumerator of what the block would take; " \
          "in_batches, for the gem, yields relations of the model (on a collection, untyped) and returns nil, or without a block a BatchEnumerator."
    after "relation_iteration"

    stands_on "activerecord",
      "lib/active_record/relation/batches.rb" => [
        "ActiveRecord::Batches#find_each: records.each(&block)",
        "ActiveRecord::Batches#find_in_batches: yield batch.to_a",
        "ActiveRecord::Batches#in_batches: return BatchEnumerator.new(of: of, start: start, finish: finish, relation: self, cursor: cursor, order: order, use_ranges: use_ranges)",
        "ActiveRecord::Batches#in_batches: batch_on_loaded_relation(",
        "ActiveRecord::Batches#in_batches: batch_on_unloaded_relation(",
        "ActiveRecord::Batches#batch_on_loaded_relation: yield subrelation",
        "ActiveRecord::Batches#batch_on_loaded_relation: nil",
        "ActiveRecord::Batches#batch_on_unloaded_relation: nil"
      ],
      "lib/active_record/scoping/named.rb" => ["ActiveRecord::Scoping::Named::ClassMethods#all: default_scoped(all_queries: all_queries)"]
    # The delegate line of a model's own object is held by its digest in
    # the gem's file, not by a marker: a marker in a class body holds no
    # body.
    stands_on "activerecord", "lib/active_record/querying.rb" => []
    # The method that a `delegate` line becomes is written by these two.
    stands_on "activesupport",
      "lib/active_support/core_ext/module/delegation.rb" => ["def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"],
      "lib/active_support/delegation.rb" => ["ActiveSupport::Delegation::<<self#generate: owner.module_eval(method_def.join(\";\"), file, line)"]
    at_run_time "the rows a batch loads", free: "a batch yields whatever rows the relation loads, and the types name only the model's class, " \
      "which each loaded record is an instance of"
    # It runs both on a relation, a loaded relation, a collection, and a
    # model's class, on tables of its own, with a block and without one.
    observed_by "relation_batches_conformance"
    assumes "a model's relation class, its collection class, and its own object answer find_each, find_in_batches, and in_batches with Active Record's own defs; " \
            "the gem withholds the type where the app holds another"

    OPTIONS = "?start: untyped, ?finish: untyped, ?batch_size: untyped, ?error_on_ignore: untyped, ?cursor: untyped, ?order: untyped"

    # The two overloads of each method for the records of a model, as
    # `%{model}` or a name: the block's parameter, and what the enumerator
    # gives.
    def self.overloads(method, model)
      yielded = method == "find_each" ? model : "::Array[#{model}]"
      ["(#{OPTIONS}) { (#{yielded}) -> void } -> nil", "(#{OPTIONS}) -> ::Enumerator[#{yielded}, nil]"]
    end

    def self.type(method, model) = overloads(method, model).join(" | ")

    BATCHES = ["ActiveRecord::Batches#in_batches", "ActiveRecord::Batches#batch_on_loaded_relation", "ActiveRecord::Batches#batch_on_unloaded_relation"].freeze
    BY = {
      "find_each" => ["ActiveRecord::Batches#find_each", "ActiveRecord::Batches#find_in_batches", *BATCHES],
      "find_in_batches" => ["ActiveRecord::Batches#find_in_batches", *BATCHES]
    }.freeze
    # The parameters of a delegate line's def, as the skeleton writes
    # them: generate writes (...) when it cannot read the target's method.
    SHAPE = "(*untyped, **untyped)"
    DELEGATE = ["Module#delegate", "ActiveSupport::Delegation::<<self#generate"].freeze

    %w[find_each find_in_batches].each do |method|
      %w[ActiveRecord_Relation ActiveRecord_Associations_CollectionProxy].each do |made|
        gives "%{model}::#{made}##{method}", type(method, "::%{model}"), by: BY.fetch(method), expands: "models", answered_by: "ActiveRecord::Batches"
      end
      # The model's own object hands the call to `all`, a relation of the
      # model, with the delegate line of Querying.
      gives "%{model}::<<self##{method}", type(method, "::%{model}"), defined_by: "delegate(*QUERYING_METHODS, to: :all)", shape: SHAPE,
        by: [*DELEGATE, "ActiveRecord::Scoping::Named::ClassMethods#all", *BY.fetch(method)], expands: "models", answered_by: "ActiveRecord::Querying"
    end

    # in_batches on a model's relation yields each batch as a relation of
    # the model's relation class and returns nil; without a block it
    # returns a BatchEnumerator, which takes delete_all and the rest on
    # each batch. On the model it batches `all`, which under an
    # association's scoping is the association relation, so its block
    # takes either. A collection yields its batches as the model's
    # association relation, whose readers no contract has read, so its
    # block takes untyped. The gem alone gets the type: the sheets of the
    # pipeline name no relation class to yield.
    IN_BATCHES_OPTIONS = "?of: ::Integer, ?start: ::Integer, ?finish: ::Integer, ?load: bool, ?error_on_ignore: bool, ?cursor: untyped, " \
                         "?order: untyped, ?use_ranges: bool?"
    def self.in_batches(batch) = "(#{IN_BATCHES_OPTIONS}) { (#{batch}) -> void } -> nil | (#{IN_BATCHES_OPTIONS}) -> ::ActiveRecord::Batches::BatchEnumerator"

    IN_BATCHES = in_batches("::%{model}::ActiveRecord_Relation")
    gives "%{model}::ActiveRecord_Relation#in_batches", IN_BATCHES, by: BATCHES, expands: "models", answered_by: "ActiveRecord::Batches"
    gives "%{model}::ActiveRecord_Associations_CollectionProxy#in_batches", in_batches("untyped"), by: BATCHES, expands: "models",
      answered_by: "ActiveRecord::Batches"
    gives "%{model}::<<self#in_batches", in_batches("(::%{model}::ActiveRecord_Relation | ::%{model}::ActiveRecord_AssociationRelation)"), defined_by: "delegate(*QUERYING_METHODS, to: :all)", shape: SHAPE,
      by: [*DELEGATE, "ActiveRecord::Scoping::Named::ClassMethods#all", *BATCHES], expands: "models", answered_by: "ActiveRecord::Querying"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?

      page.observed
      rows = sheets.map do |sheet|
        target = sheet.target
        members = %w[find_each find_in_batches].map do |method|
          head = "  def #{method}: "
          pad = " " * (head.size - 2)
          "#{head}#{overloads(method, target).join("\n#{pad}| ")}\n"
        end.join
        sheet.member(:batches, members, on: %i[collection relation])
        sheet.member(:batches, members.gsub("  def ", "  def self."), on: %i[model])
        { name: sheet.name, collection: !!sheet.facts[:collection] }
      end
      page.note(models: rows)
    end

    # A model's rows, its collection where it has one, and the model:
    # find_each yields its records and find_in_batches arrays of them, and
    # a block that takes a record for an integer is refused.
    def self.examples(probe, report)
      models = report.fetch("models")
      model = models.find { _1.fetch("collection") } || models.first or return
      target = "::#{model.fetch('name')}"
      rows = "#{target}::#{model.fetch('collection') ? '_Rows' : '_Query'}"
      probe.accepts "rows.find_each { |row| row }", rows:, as: "nil"
      probe.accepts "rows.find_in_batches { |batch| batch }", rows:, as: "nil"
      probe.accepts "rows.find_each", rows:, as: "::Enumerator[#{target}, nil]"
      probe.accepts "rows.find_in_batches", rows:, as: "::Enumerator[::Array[#{target}], nil]"
      probe.refuses "rows.find_each { |row| Integer.sqrt(row) }", rows:, because: "Ruby::ArgumentTypeMismatch"
    end

    # For each model, Lean decides that the overloads of find_each and
    # find_in_batches on its relation, and on its collection where it has
    # one, are the ones the batches give.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        name = model.fetch("name")
        ["_Query", *("_Rows" if model.fetch("collection"))].each do |declaration|
          %w[find_each find_in_batches].each do |method|
            written = signatures.overloads("::#{name}::#{declaration}", method, kind: :instance).map { decoded(_1, lean) }
            lean.decide "batches", lean.tag(method == "find_each" ? :each : :in_batches), lean.word("::#{name}"), lean.list(written),
              about: "#{name}::#{declaration}: #{method} yields the records and returns nil"
          end
        end
      end
    end

    class << self
      # One written overload, as its options, the block's parameter, and
      # the result. A type written another way keeps its text, and Lean
      # refuses it.
      def decoded(overload, lean)
        type = RBS::Parser.parse_method_type(overload)
        function = type.type
        options = function.optional_keywords.map { |key, value| "#{key}: #{value}" }
        options = ["(#{type})"] unless function.required_positionals.empty? && function.optional_positionals.empty? && function.rest_positionals.nil? &&
                                       function.trailing_positionals.empty? && function.required_keywords.empty? && function.rest_keywords.nil?
        block = type.block
        parameter = block&.type&.required_positionals&.first&.type
        element = if block.nil? then "none"
                  elsif block.required && parameter && block.type.param_to_s == parameter.to_s && block.type.return_to_s == "void"
                    "(some #{shape(parameter, lean)})"
                  else
                    "(some (.other #{lean.string("{ (#{block.type.param_to_s}) -> #{block.type.return_to_s} }")}))"
                  end
        lean.tuple(lean.list(options.map { lean.string(_1) }), element, result(function.return_type, lean))
      end

      private

      # A record of a class, an array of them, or a type written another way.
      def shape(type, lean)
        if type.is_a?(RBS::Types::ClassInstance) && type.args.empty?
          "(.record #{lean.string(type.to_s)})"
        elsif type.is_a?(RBS::Types::ClassInstance) && type.name.to_s == "::Array" && type.args.one? &&
              type.args.first.is_a?(RBS::Types::ClassInstance) && type.args.first.args.empty?
          "(.array #{lean.string(type.args.first.to_s)})"
        else
          "(.other #{lean.string(type.to_s)})"
        end
      end

      # nil, an enumerator of a shape over nil, or a type written another way.
      def result(type, lean)
        if type.is_a?(RBS::Types::Bases::Nil)
          ".nothing"
        elsif type.is_a?(RBS::Types::ClassInstance) && type.name.to_s == "::Enumerator" && type.args.size == 2 && type.args.last.is_a?(RBS::Types::Bases::Nil)
          "(.enumerator #{shape(type.args.first, lean)})"
        else
          "(.other #{lean.string(type.to_s)})"
        end
      end

    end
  end
end

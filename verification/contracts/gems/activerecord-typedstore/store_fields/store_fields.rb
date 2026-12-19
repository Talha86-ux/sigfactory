# frozen_string_literal: true

# Check the builder passed to the store block and what a field declaration
# returns. The model's attribute readers and stored values are outside this rule.
require_relative "../../../contract"

module Contracts
  class StoreFields < Contract
    about "A typed store yields its builder. Its string, boolean and integer declarations return field definitions."
    stands_on "activerecord-typedstore",
      "lib/active_record/typed_store/extension.rb" => [
        "ActiveRecord::TypedStore::Extension#typed_store: dsl = DSL.new(store_attribute, options, &block)"
      ],
      "lib/active_record/typed_store/dsl.rb" => [
        "ActiveRecord::TypedStore::DSL#initialize: yield self"
      ],
      "lib/active_record/typed_store/field.rb" => [
        "ActiveRecord::TypedStore::Field#initialize: @name = name"
      ]
    at_run_time "the store name, field names and options", :argument
    observed_by "store_fields_conformance", on: :archives
    assumes "the standard constructors of the store builder and field"

    BUILDER = "ActiveRecord::TypedStore::DSL"
    STORE = "ActiveRecord::TypedStore::Extension#typed_store"
    gives STORE, "(untyped store_attribute, ?untyped options) { (::ActiveRecord::TypedStore::DSL) -> untyped } -> untyped",
      by: [STORE, "#{BUILDER}#initialize"]

    # The same statement defines all three methods. Its body is part of
    # the digest, so a change to the expression it returns stops the rule.
    DEFINITION = "define_method(type) do |name, **options|\n        @fields[name] = Field.new(name, type, options)\n      end"
    SHAPE = "(untyped name, **untyped options)"
    %w[string boolean integer].each do |name|
      gives "#{BUILDER}##{name}", "#{SHAPE} -> ::ActiveRecord::TypedStore::Field",
        by: ["#{BUILDER}#initialize", "ActiveRecord::TypedStore::Field#initialize"], defined_by: DEFINITION, shape: SHAPE
    end

    # Only the gem writes these types. It checks the actual method
    # definitions, including the generated methods, in the loaded app.
    def self.write(page)
      page.observed(model_self: true, builder: true, fields: %w[string boolean integer])
    end

    # StoreFields.lean holds what the conformance saw to the model, and
    # the types the gem ships to what the model gives: the block gets the
    # builder, and each declaration returns its Field. The contract
    # writes no signature of its own, so the types are read from `gives`.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      flag = ->(value) { value == true ? "true" : "false" }
      shipped = gives.to_h { [_1.fetch(:method), _1.fetch(:type)] }
      argument = shipped.fetch(STORE)[/\{ \(::(\S+)\) ->/, 1].to_s
      returns = %w[string boolean integer].map { shipped.fetch("#{BUILDER}##{_1}")[/-> ::(\S+)\z/, 1].to_s }
      lean.decide "agrees", flag.(seen.fetch("model_self")), flag.(seen.fetch("builder")), lean.list(seen.fetch("fields").map { lean.string(_1) }),
        lean.string(argument), lean.list(returns.map { lean.string(_1) }),
        about: "The store block got its builder, and each declaration gave its Field, as the shipped types say."
    end
  end
end

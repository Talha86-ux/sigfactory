# frozen_string_literal: true

# The contract of a String as the value of an integer primary key: every
# way from where, find_by, and find to the query hands the id to the
# key's type, whose serialize reads a numeric String as its to_i and any
# other String as no value. So a String finds the same record an Integer
# finds, or none, and the result has the same type. README.md beside this
# file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It says on each sheet of a model with the implicit id that the id key
# also takes a String (`sheet.found(key_strings:)`), and the where
# conditions write it.
#
# Boundary: this file reads each model's schema columns and what its
# class body says of its primary key. It loads no gem;
# integer_keys_conformance.rb finds records by String ids on the
# bundle's own Active Record.

require_relative "../../../contract"

module Contracts
  class IntegerKeys < Contract
    about "The implicit integer id of a model takes a String where it takes an Integer: Active Record serializes it through the key's type, a numeric String to its to_i and any other String to no row, so the result is the record an Integer gives, or none."
    # It reads the primary key that the subqueries contract reads, and
    # tells the where conditions, which come after the keys.
    after "subqueries"

    stands_on "activemodel",
      "lib/active_model/type/integer.rb" => ["ActiveModel::Type::Integer#serialize: int = value.to_i", "ActiveModel::Type::Integer#serialize: return if non_numeric_string?(value)"],
      "lib/active_model/attribute.rb" => ["ActiveModel::Attribute#_value_for_database: type.serialize(value)"]
    stands_on "activerecord",
      # A model's find with one id runs a cached statement, which binds
      # the id with the key's type.
      "lib/active_record/core.rb" => [
        "ActiveRecord::Core::ClassMethods#find: return super if StatementCache.unsupported_value?(id)",
        "ActiveRecord::Core::ClassMethods#find: cached_find_by([primary_key], [id]) ||",
        "ActiveRecord::Core::ClassMethods#cached_find_by: statement.execute(values.flatten, connection).then do |r|"
      ],
      "lib/active_record/statement_cache.rb" => [
        "ActiveRecord::StatementCache::BindMap#bind: @indexes.each_with_index { |offset, i| bas[offset] = bas[offset].with_cast_value(values[i]) }",
        "ActiveRecord::StatementCache#execute: async ? Promise::Complete.new([]) : []"
      ],
      "lib/active_record/relation/query_attribute.rb" => [
        "ActiveRecord::Relation::QueryAttribute#with_cast_value: QueryAttribute.new(name, value, type)",
        "ActiveRecord::Relation::QueryAttribute#value_for_database: @value_for_database = _value_for_database unless defined?(@value_for_database)"
      ],
      # A relation's find and a where on the key bind the value the same
      # way, and several values are serialized one by one.
      "lib/active_record/relation/predicate_builder.rb" => [
        "ActiveRecord::PredicateBuilder#build_bind_attribute: Relation::QueryAttribute.new(column_name, value, table.type(column_name))"
      ],
      "lib/active_record/relation/predicate_builder/basic_object_handler.rb" => [
        "ActiveRecord::PredicateBuilder::BasicObjectHandler#call: bind = predicate_builder.build_bind_attribute(attribute.name, value)"
      ],
      "lib/arel/nodes/homogeneous_in.rb" => [
        "Arel::Nodes::HomogeneousIn#casted_values: type.serialize(raw_value) if type.serializable?(raw_value)"
      ],
      "lib/active_record/relation/finder_methods.rb" => [
        "ActiveRecord::FinderMethods#find: find_with_ids(*args)",
        "ActiveRecord::FinderMethods#find_with_ids: result = find_one(ids.first)",
        "ActiveRecord::FinderMethods#find_one: where(primary_key => id)",
        "ActiveRecord::FinderMethods#find_one: raise_record_not_found_exception!(id, 0, 1) unless record",
        "ActiveRecord::FinderMethods#find_some: relation = where(primary_key => ids)",
        "ActiveRecord::FinderMethods#find_some_ordered: relation = relation.where(primary_key => ids)",
        "ActiveRecord::FinderMethods#cast_primary_key: model.type_for_attribute(primary_key).cast(id)"
      ],
      "lib/active_record/associations/collection_proxy.rb" => ["ActiveRecord::Associations::CollectionProxy#find: @association.find(*args)"],
      "lib/active_record/associations/collection_association.rb" => [
        "ActiveRecord::Associations::CollectionAssociation#find: scope.find(*args)",
        "ActiveRecord::Associations::CollectionAssociation#find_by_scan: record = load_target.detect { |r| id == r.id.to_s }"
      ]
    at_run_time "primary_key", assumed: "a model whose table has the implicit id column and whose class body does not set the primary key keeps id as its primary key, of the integer type"
    at_run_time "the type of the key", assumed: "the adapter's type of the id column serializes as Active Model's integer type: SQLite's, Postgres', and MySQL's integer types inherit its serialize"
    # It finds records by String ids on a table of its own in memory, on
    # the model, a relation, and a collection, one id and several, and
    # with Strings that name no row.
    accepts_string_ids
    observed_by "integer_keys_conformance"
    assumes "A model with the implicit id column does not set another primary key or another type for id outside its class body"

    # What the conformance must have seen for the key to take a String.
    SEEN = %i[model relation collection loaded several find_by where missing out_of_range].to_h { [_1, true] }.freeze
    STRING = "::String"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      page.observed(**SEEN)
      rows = sheets.map do |sheet|
        keyed = keyed?(sheet)
        sheet.found(key_strings: STRING) if keyed
        { name: sheet.name, strings: keyed }
      end
      page.note(models: rows)
    end

    # IntegerKeys.lean holds what the conformance saw to the model of the
    # key's serialize: a numeric String found what its Integer finds, on
    # every way to the query, and other Strings found no row.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      lean.decide "agrees", lean.list(SEEN.keys.map { seen.fetch(_1.to_s) == true ? "true" : "false" }),
        about: "A numeric String found the record its Integer finds on every way to the query, and other Strings found none."
    end

    class << self
      # Whether the model's primary key is the implicit integer id: its
      # table has the id column create_table adds, its class body does not
      # set the primary key, and no contract before this one gave the key
      # another type (a typed id takes its own values).
      def keyed?(sheet)
        implicit = sheet.model.fetch(:columns).any? { _1[:name].to_s == "id" && _1[:implicit] }
        assigned = sheet.calls.any? { _1.name == :primary_key= } || sheet.overridden.include?(:primary_key)
        implicit && !assigned && sheet.where["id"] == "::Integer?"
      end
    end
  end
end

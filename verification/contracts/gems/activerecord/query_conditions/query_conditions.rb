# frozen_string_literal: true

# The contract of the conditions a model's query takes: the two record
# types of a model (`create_attributes`, the keys a record is created
# with, and `query_attributes`, the keys a condition names with the
# values Active Record reads for each), and the methods that take them.
# `where` takes the query record, a SQL fragment with its binds, or a
# hash of other tables' conditions, and with no argument gives the
# chain, whose `not` takes the same; `create!` takes one create record or
# an Array of them; and the relation answers `dup`, `exists?`, `count`,
# `limit`, `destroy_all`, `first!`, `first`, and `find_signed`. README.md
# beside this file says what it stands on.
#
# It is a contract of the model queries: it writes no signature itself.
# It puts the members on the sheets of the models (`page.models`), and
# the model query stage writes the sheets.
#
# Boundary: this file reads each sheet's three tables of keys (`write`
# and `where`), the model's schema columns and associations, and the
# class methods its own body defines. It loads no gem;
# query_conditions_conformance.rb runs where and create! on the bundle's
# own Active Record.

require "rbs"
require_relative "../../../../../lib/sigfactory/registry"
require_relative "../../../contract"
require "readers/schema"

module Contracts
  class QueryConditions < Contract
    about "A model's create! takes its create record or an Array of them, and where and where.not take its query record, whose keys take the values Active Record reads for each column and belongs_to, a SQL fragment, or other tables' conditions; none gives an empty query for the same model, and the relation answers dup with a copy of its own type and answers exists?, count, limit, destroy_all, or, first!, last!, take!, first, which gives a record or nil, or an Array of records for a count, and find_signed, which gives a record or nil."
    # It reads the keys of `write` and `where`, which stand whole on each
    # sheet when the members come.
    after "model_members"

    # The class's where and create! are its relation's (the delegation of
    # querying.rb), a line the model query stage stands on.
    stands_on "activerecord",
      "lib/active_record/relation/query_methods.rb" => ["ActiveRecord::QueryMethods#none: spawn.none!", "ActiveRecord::QueryMethods#none!: self", "def where(*args)", "WhereChain.new(spawn)", ["spawn.where!(*args)", "spawn._where!(args.shift, args)"],
        "def not(opts, *rest)", "@scope.where_clause += where_clause.invert", "when String", "parts = [Arel.sql(opts)]", "spawn.limit!(value)", "other.spawn", "spawn.or!(other)", "self.where_clause = where_clause.or(other.where_clause)"],
      "lib/active_record/relation/spawn_methods.rb" => ["already_in_scope?(model.scope_registry) ? model.all : clone"],
      "lib/active_record/relation.rb" => ["def destroy_all", "records.each(&:destroy).tap { reset }"],
      "lib/active_record/relation/finder_methods.rb" => ["def exists?(conditions = :none)", "return false if @none", "first || raise_record_not_found_exception!",
        "last || raise_record_not_found_exception!", "take || raise_record_not_found_exception!",
        "def first(limit = nil)", "find_nth_with_limit(0, limit)", "find_nth 0", "@offsets[index] ||= find_nth_with_limit(index, 1).first",
        "records[index, limit] || []", "relation.limit(limit).to_a",
        'c.select_rows(relation.arel, "#{model.name} Exists?").size == 1'],
      # find_signed reads the signed id and finds the record with find_by, or
      # gives nil; a relation runs the class's own inside its scope.
      "lib/active_record/signed_id.rb" => ["ActiveRecord::SignedId::ClassMethods#find_signed: find_by(primary_key => [id])",
        "ActiveRecord::SignedId::RelationMethods#find_signed: scoping { model.find_signed(...) }"],
      "lib/active_record/relation/predicate_builder.rb" => ["register_handler(Range, RangeHandler.new(self))", "register_handler(Set, ArrayHandler.new(self))",
        "# Post.where(author: author)"],
      "lib/active_record/relation/predicate_builder/range_handler.rb" => ["def call(attribute, value)",
        ["begin_bind = predicate_builder.build_bind_attribute(attribute.name, value.begin)",
          "begin_bind = predicate_builder.build_bind_attribute(attribute, value.begin)"],
        "attribute.between(RangeWithBinds.new(begin_bind, end_bind, value.exclude_end?))"],
      "lib/active_record/relation/predicate_builder/array_handler.rb" => [["values = value.map { |x| x.is_a?(Base) ? x.id : x }",
        "values = value.map { |x| x.respond_to?(:id) ? x.id : x }"], "return attribute.in([]) if value.empty?"],
      "lib/active_record/persistence.rb" => ["def create!(attributes = nil, &block)", "attributes.collect { |attr| create!(attr, &block) }", "object.save!", "object"],
      "lib/active_record/associations/collection_proxy.rb" => ["def create!(attributes = {}, &block)", "@association.create!(attributes, &block)"],
      "lib/active_record/associations/collection_association.rb" => ["record = build_record(attributes, &block)",
        "attributes.collect { |attr| _create_record(attr, raise, &block) }",
        # merge_target_lists has a line that is only `record` before this one.
        "ActiveRecord::Associations::CollectionAssociation#_create_record: record"],
      "lib/active_record/associations/has_many_association.rb" => ["update_counter_if_success(super, 1)", "saved_successfully"]
    at_run_time "value", :argument
    at_run_time "registered handlers of the predicate builder",
      assumed: "the predicate builder reads a Range and a Set with the handlers its constructor registers: the conformance runs a range, an endless range, a set, a record, and an association's record and set through where"
    at_run_time "@none",
      free: "none! returns the same relation whether it was empty or not, and exists? gives a boolean on either branch, and the members type it bool"
    at_run_time "@offsets",
      free: "find_nth keeps the first record of a limit of one, or nil, which first gives back as it is"
    at_run_time "loaded?",
      free: "a loaded relation and one that queries both give an Array of the model's records, and first takes the first of it"
    # It runs where and create! on tables of its own in memory.
    observed_by "query_conditions_conformance"
    assumes "Ordinary Active Record conditions and creation, with no custom none, where, create!, or predicate handler",
      "A model that defines none, where or create! on its class keeps its own"

    # What the conformance must have seen for the members to stand.
    SEEN = %i[range outside endless set empty_set association association_set other_association nil_association cast_range
      time_range record_id table negated_table negated_join empty_scope duplicate].to_h { [_1, true] }.freeze

    # The value a datetime column takes in the stage's tables of keys.
    TIME_INPUT = "::Time | ::ActiveSupport::TimeWithZone | ::String | nil"
    TIME_RANGE = "::Range[(::Time | ::ActiveSupport::TimeWithZone | nil)]"

    def self.simple_optional?(type) = type.match?(/\A::[A-Z]\w*(?:::[A-Z]\w*)*\?\z/)

    # The values a column's condition takes: its type or a list of it; a
    # finite or endless range binds its ends and a Set is read as a list,
    # where the type is one class or nil; and a record stands for its id
    # (PredicateBuilder#build calls id on any value that answers it).
    def self.where_column(type)
      listed = "#{type} | ::Array[#{type}]"
      return "#{listed} | #{TIME_RANGE}" if type == TIME_INPUT
      return listed unless simple_optional?(type)
      inner = type.delete_suffix("?")
      record = inner == "::Integer" ? " | ::ActiveRecord::Base" : ""
      "#{listed} | ::Set[#{type}] | ::Range[(#{inner} | nil)]#{record}"
    end

    # A belongs_to's condition takes its record, a list of them, or a Set.
    def self.where_association(type)
      listed = "#{type} | ::Array[#{type}]"
      simple_optional?(type) ? "#{listed} | ::Set[#{type}]" : listed
    end

    def self.on_class(members) = members.gsub(/^  def /, "  def self.")

    at_run_time "the empty relation flag and the query clauses",
      free: "or copies one of two relations of the same model, or raises if the clauses cannot be combined"

    def self.write(page)
      sheets = page.models
      return if sheets.empty?
      page.observed(**SEEN)
      # A condition names the SQL table itself. An association name can
      # suggest a table even if we cannot type the association reader.
      tables = sheets.group_by { _1.model[:table] }.filter_map do |table, owners|
        next unless owners.one? && table.to_s.match?(Schema::IDENT)
        other = owners.first
        [table, other.name, other.model[:stem]]
      end
      rows = sheets.map { conditions(_1, tables) }
      page.note(models: rows)
    end

    # The members of one sheet, and its row of the report.
    def self.conditions(sheet, tables)
      model, target = sheet.model, sheet.target
      query_types = sheet.where
      fields_type = sheet.write.map { |key, type| "?#{key}: #{type}" }.join(", ")
      associations = model.fetch(:associations).filter_map { _1[:name] if _1[:kind] == :belongs_to && _1[:type] }
      # A contract before this one may name a type that every typed key takes
      # besides its own, such as a relation, which Active Record reads as a
      # subquery on any key (contracts/gems/activerecord/subqueries).
      relation = sheet.facts[:where_relation]
      # A contract before this one may say that the primary key also takes
      # a String, which Active Record reads through the key's type
      # (contracts/gems/activerecord/integer_keys).
      strings = sheet.facts[:key_strings]
      query_fields = query_types.map { |key, type|
        text = " | #{strings} | ::Array[#{strings}]" if strings && key == "id"
        "?#{key}: #{associations.include?(key) ? where_association(type) : where_column(type)}#{text}#{" | #{relation}" if relation}"
      }.join(", ")
      # A column no type is read for, such as a float, and a belongs_to the
      # contract did not resolve still name a condition Active Record reads:
      # the key stays checked, the value untyped.
      loose_keys = model.fetch(:columns).filter_map { _1.fetch(:name).to_s unless _1[:type] } +
        model.fetch(:associations).filter_map { _1[:name].to_s if _1[:kind] == :belongs_to && !_1[:type] }
      loose_keys = loose_keys.uniq.select { _1.match?(Schema::IDENT) && !query_types.key?(_1) }
      query_fields = [query_fields, *loose_keys.map { "?#{_1}: untyped" }].reject(&:empty?).join(", ")
      # A hash under the model's own table name holds that table's columns.
      table_key = model[:table] if model[:table].to_s.match?(Schema::IDENT) &&
        !query_types.key?(model[:table]) && model.fetch(:associations).none? { _1[:name] == model[:table] }
      table_key = nil if query_fields.empty?
      query_fields += ", ?#{table_key}: { #{query_fields} }" if table_key
      sheet.member(:types, "  type create_attributes = { #{fields_type} }\n  type query_attributes = { #{query_fields} }\n", on: %i[model])
      # A String is a SQL fragment, with its binds after it; the rows it
      # selects are not typed, only that the result is the model's query.
      # A Hash under a key is a joined table's conditions (Rails reads any
      # Hash value as a table), so a key that names another table passes
      # with its conditions untyped. The own table's key goes there too.
      # A String key names a column, or a table's column after a dot, and
      # its value stays untyped.
      query = "  def where: (#{target}::query_attributes) -> #{target}::_Query\n" \
        "           | () -> #{target}::_WhereChain\n" \
        "           | (::String, *untyped) -> #{target}::_Query\n" \
        "           | (::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> #{target}::_Query\n"
      create = "  def create!: (?#{target}::create_attributes) -> #{target}\n" \
        "             | (::Array[#{target}::create_attributes]) -> ::Array[#{target}]\n"
      empty = "  def none: () -> #{target}::_Query\n"
      class_none = !sheet.overridden.include?(:none)
      sheet.member(:none, on_class(empty), on: %i[model]) if class_none
      sheet.member(:none, empty, on: %i[collection relation])
      class_where = !sheet.overridden.include?(:where)
      class_create = !sheet.overridden.include?(:create!)
      sheet.member(:where, on_class(query), on: %i[model]) if class_where
      sheet.member(:where, query, on: %i[collection relation left])
      sheet.member(:create, on_class(create), on: %i[model]) if class_create
      sheet.member(:create, create, on: %i[collection])
      edges = model.fetch(:associations)
      joined = tables.filter_map do |table, name, stem|
        next if name == sheet.name || query_types.key?(table) || loose_keys.include?(table)
        next unless edges.any? { |edge| edge[:target] == name || (stem && edge[:kind] == :belongs_to && edge[:name] == stem) }
        [table, name]
      end
      negated = joined.map { |table, name| "         | ({ #{table}: ::#{name}::query_attributes }) -> #{target}::_Query\n" }.join
      # missing and associated take association names and give the relation
      # back joined on them; the names stay unchecked.
      sheet.member(:where, "  def not: (#{target}::query_attributes) -> #{target}::_Query\n" \
        "         | (::String, *untyped) -> #{target}::_Query\n" \
        "#{negated}  def missing: (*untyped) -> #{target}::_Query\n  def associated: (*untyped) -> #{target}::_Query\n", on: %i[chain])
      sheet.member(:finders, "  def dup: () -> self\n  def exists?: () -> bool\n             | (untyped) -> bool\n" \
        "  def count: () -> ::Integer\n           | (::Symbol | ::String) -> ::Integer\n" \
        "  def limit: (::Integer?) -> #{target}::_Query\n" \
        "  def destroy_all: () -> ::Array[#{target}]\n" \
        "  def or: (#{target}::_Query) -> #{target}::_Query\n" \
        "  def last!: () -> #{target}\n" \
        "  def take!: () -> #{target}\n" \
        "  def first!: () -> #{target}\n" \
        "  def first: #{Sigfactory::Registry.finder_types(target).join("\n           | ")}\n" \
        "  def find_signed: (untyped signed_id, ?purpose: untyped, ?on_rotation: untyped) -> #{target}?\n", on: %i[relation])
      sheet.found(class_none:, class_where:, class_create:)
      keys = query_types.map { |key, type| { name: key, kind: associations.include?(key) ? :association : :column, type:, strings: !!(strings && key == "id") } } +
        loose_keys.map { { name: _1, kind: :loose, type: "untyped", strings: false } }
      { name: sheet.name, fields: sheet.write, keys:, joined:, table_key:, relation:, class_none:, class_where:, class_create:, collection: sheet.facts.fetch(:collection) }
    end

    # The uses of one model whose class takes create! and where with an
    # integer id: one record and a batch, a condition and its range, a SQL
    # fragment and its negation, exists? and destroy_all; and an unknown
    # key, a batch taken as one record, and a range of Strings on the id,
    # which are refused.
    def self.examples(probe, report)
      row = report.fetch("models").find { _1.fetch("class_where") && _1.fetch("class_create") && _1.fetch("fields")["id"] == "::Integer?" } or return
      owner = "::#{row.fetch('name')}"
      missing = +"unknown_sigfactory_field"
      missing << "_" while row.fetch("keys").any? { _1.fetch("name") == missing }
      probe.accepts "#{owner}.create!(id: 1)", as: owner
      probe.accepts "#{owner}.create!([{ id: 2 }, { id: 3 }])", as: "::Array[#{owner}]"
      probe.accepts "#{owner}.where(id: 1).dup.count", as: "::Integer"
      probe.accepts "#{owner}.where(id: 1).exists?", as: "bool"
      probe.accepts "#{owner}.where(id: 1).destroy_all", as: "::Array[#{owner}]"
      probe.accepts "#{owner}.where(id: 1).or(#{owner}.where(id: 2)).last!", as: owner
      probe.accepts "#{owner}.where(id: 1).take!", as: owner
      probe.accepts "#{owner}.where(id: 1).first", as: "#{owner}?"
      probe.accepts "#{owner}.where(id: 1).first(2)", as: "::Array[#{owner}]"
      probe.refuses "#{owner}.where(id: 1).first", as: owner
      probe.accepts "#{owner}.where(id: 1).find_signed(\"token\", purpose: :share)", as: "#{owner}?"
      probe.refuses "#{owner}.where(id: 1).find_signed(\"token\")", as: owner
      probe.accepts "#{owner}.where(\"id = ?\", 1).where.not(\"id = 2\")", as: "#{owner}::_Query"
      probe.accepts "#{owner}.where(id: 1..2)", as: "#{owner}::_Query"
      probe.refuses "#{owner}.where(#{missing}: 1)", because: "Ruby::UnresolvedOverloading"
      probe.refuses "#{owner}.create!([{ id: 1 }])", as: owner
      # A string range is not a range of the integer column.
      probe.refuses "#{owner}.where(id: \"a\"..\"z\")", because: "Ruby::UnresolvedOverloading"
      # Where a contract before this one said that the id takes a String
      # (contracts/gems/activerecord/integer_keys): a String and a list of
      # them, and a Symbol, which the key still refuses.
      row = report.fetch("models").find { |model| model.fetch("class_where") && model.fetch("keys").any? { _1.fetch("strings") } } or return
      owner = "::#{row.fetch('name')}"
      probe.accepts "#{owner}.where(id: \"1\").exists?", as: "bool"
      probe.accepts "#{owner}.where(id: [\"1\", \"2\"]).exists?", as: "bool"
      probe.refuses "#{owner}.where(id: :one)", because: "Ruby::UnresolvedOverloading"
    end

    # The overloads of each method the contract writes, by the tag the
    # Lean model gives it, as RBS prints them for a model named N.
    FORMS = {
      "emptyRelation" => "() -> ::N::_Query",
      "copy" => "() -> self",
      "query" => "(::N::query_attributes) -> ::N::_Query",
      "chain" => "() -> ::N::_WhereChain",
      "fragment" => "(::String, *untyped) -> ::N::_Query",
      "tables" => "(::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> ::N::_Query",
      "createOne" => "(?::N::create_attributes) -> ::N",
      "createMany" => "(::Array[::N::create_attributes]) -> ::Array[::N]",
      "relation" => "(::N::_Query) -> ::N::_Query",
      "record" => "() -> ::N",
      "records" => "() -> ::Array[::N]",
      "optional" => "() -> ::N?",
      "limited" => "(::Integer) -> ::Array[::N]",
      "signed" => "(untyped signed_id, ?purpose: untyped, ?on_rotation: untyped) -> ::N?"
    }.freeze

    # For each model, Lean decides that its query record holds every key
    # with the values the rule gives its kind and type, under the table's
    # key too; that its create record holds every key of `write`, none
    # required; and that where, create!, where.not, first!, first,
    # find_signed, and destroy_all have their overloads on each declaration that got them.
    def self.certify(lean, report, signatures)
      report.fetch("models").each do |model|
        name = model.fetch("name")
        owner = "::#{name}"
        keys = model.fetch("keys")
        table = model["table_key"]
        aliases = signatures.members(owner).grep(RBS::AST::Declarations::TypeAlias).to_h { [_1.name.to_s, _1.type] }
        relation = model["relation"]
        query = decode_query(lean, aliases["query_attributes"], keys, table, relation)
        lean.decide "queryWritten", lean.list(keys.map { key(lean, _1) }), table ? "(some #{lean.word(table)})" : "none", (!relation.nil?).to_s, query,
          about: "#{owner}::query_attributes holds each key with the values its kind and type take"
        created, required = decode_create(lean, aliases["create_attributes"])
        expected = model.fetch("fields").map { |field, type| lean.tuple(lean.word(field), lean.string(RBS::Parser.parse_type(type).to_s)) }
        lean.decide "createWritten", lean.list(expected), created, required.to_s,
          about: "#{owner}::create_attributes holds each key of the model's writes, none required"
        declarations = [[owner, :singleton, "where", model.fetch("class_where")], [owner, :singleton, "create!", model.fetch("class_create")],
          [owner, :singleton, "none", model.fetch("class_none")], ["#{owner}::_Query", :instance, "none", true],
          ["#{owner}::_Rows", :instance, "none", model.fetch("collection")],
          ["#{owner}::_Query", :instance, "where", true], ["#{owner}::_WhereChain", :instance, "not", true],
          ["#{owner}::_Query", :instance, "or", true], ["#{owner}::_Query", :instance, "last!", true],
          ["#{owner}::_Query", :instance, "take!", true], ["#{owner}::_Query", :instance, "first!", true], ["#{owner}::_Query", :instance, "first", true],
          ["#{owner}::_Query", :instance, "find_signed", true],
          ["#{owner}::_Query", :instance, "destroy_all", true], ["#{owner}::_Query", :instance, "dup", true],
          ["#{owner}::_Rows", :instance, "where", model.fetch("collection")], ["#{owner}::_Rows", :instance, "create!", model.fetch("collection")]]
        declarations.each do |declaration, kind, method, written|
          next unless written
          kind_tag = lean.tag(METHODS.fetch(method))
          joined = method == "not" ? model.fetch("joined") : []
          tables = joined.map { |table, other| lean.tuple(lean.word(table), lean.string(other)) }
          kind_tag = "(.negation #{lean.list(tables)})" if method == "not"
          overloads = signatures.overloads(declaration, method, kind:).map do |text|
            index = joined.index do |table, other|
              shape = "({ #{table}: ::#{other}::query_attributes }) -> ::#{name}::_Query"
              RBS::Parser.parse_method_type(shape).to_s == text
            end
            index ? "(.joined #{tables.fetch(index)})" : decode_overload(text, name)
          end
          lean.decide "methodWritten", kind_tag, lean.list(overloads),
            about: "#{declaration}#{kind == :singleton ? '.' : '#'}#{method} has the overloads of the rule"
        end
      end
    end

    METHODS = { "none" => :emptyScope, "dup" => :duplicate, "where" => :where, "create!" => :create, "not" => :negation, "or" => :combine,
      "first!" => :required_finder, "last!" => :required_finder, "take!" => :required_finder, "first" => :first, "find_signed" => :findSigned, "destroy_all" => :destroy_all }.freeze

    class << self
      private

      def key(lean, row)
        type = row.fetch("type")
        "{ name := #{lean.word(row.fetch('name'))}, kind := #{lean.tag(row.fetch('kind').to_sym)}, simple := #{simple_optional?(type)}, " \
          "integer := #{type == '::Integer?'}, time := #{type == TIME_INPUT}, strings := #{row.fetch('strings', false)} }"
      end

      # The written query record, in the words of the model: each field
      # with the values its type takes, and the table key's record apart.
      def decode_query(lean, type, keys, table, relation)
        return "{ fields := [], table := none, required := 1 }" unless type.is_a?(RBS::Types::Record)
        types = keys.to_h { [_1.fetch("name"), _1.fetch("type")] }
        fields = type.all_fields.transform_keys(&:to_s)
        required = fields.count { |_, (_, required)| required }
        nested = nil
        if table && fields.key?(table)
          inner = fields.delete(table).first
          if inner.is_a?(RBS::Types::Record)
            nested = inner.all_fields.transform_keys(&:to_s)
            required += nested.count { |_, (_, required)| required }
          end
        end
        decode = ->(entries) { lean.list(entries.map { |name, (written, _)| lean.tuple(lean.word(name), lean.list(arms(written, types[name], relation))) }) }
        table_text = nested ? "(some #{lean.tuple(lean.word(table), decode.(nested))})" : "none"
        "{ fields := #{decode.(fields)}, table := #{table_text}, required := #{required} }"
      end

      # The values one field takes, by the tags of the model: the type and
      # a list of it, then each form the rule can add, in its order, and
      # the relation every typed key takes where a contract named one.
      def arms(written, type, relation)
        return [".other"] unless type
        return written.is_a?(RBS::Types::Bases::Any) ? [".untyped"] : [".other"] if type == "untyped"
        declared = RBS::Parser.parse_type(type)
        own = declared.is_a?(RBS::Types::Union) ? declared.types : [declared]
        given = written.is_a?(RBS::Types::Union) ? written.types : [written]
        listed = RBS::Parser.parse_type("::Array[#{type}]")
        return [".other"] unless given.first(own.size) == own && given[own.size] == listed
        inner = type.delete_suffix("?")
        forms = { ".set" => "::Set[#{type}]", ".range" => "::Range[(#{inner} | nil)]", ".record" => "::ActiveRecord::Base", ".string" => "::String", ".strings" => "::Array[::String]",
          ".timeRange" => TIME_RANGE, ".subquery" => relation }.compact
          .transform_values { RBS::Parser.parse_type(_1) }
        [".listed"] + given.drop(own.size + 1).map { |arm| forms.key(arm) || ".other" }
      end

      def decode_create(lean, type)
        return [lean.list([]), 1] unless type.is_a?(RBS::Types::Record)
        fields = type.all_fields.transform_keys(&:to_s)
        [lean.list(fields.map { |name, (written, _)| lean.tuple(lean.word(name), lean.string(written.to_s)) }), fields.count { |_, (_, required)| required }]
      end

      def decode_overload(text, name)
        form = FORMS.find { |_, shape| RBS::Parser.parse_method_type(shape.gsub("::N", "::#{name}")).to_s == text }
        form ? ".#{form.first}" : ".other"
      end
    end
  end
end

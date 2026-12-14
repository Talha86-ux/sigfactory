# frozen_string_literal: true

require "json"
require "rbs"
require_relative "portable_temporal"
require_relative "../models/portable_validations"
require_relative "portable_record_factories"
require_relative "portable_string_builders"
require_relative "portable_ordered_finders"
require_relative "portable_model_queries"
require_relative "../models/model_certificates"

module ModelQueryCertificates
  def self.members(declarations, owner)
    declarations.select { _1.respond_to?(:members) && _1.name.to_s == owner }.flat_map(&:members)
  end

  def self.definition(members, name, kind)
    methods = members.grep(RBS::AST::Members::MethodDefinition).select { _1.name == name && _1.kind == kind }
    raise "Missing or ambiguous #{kind} #{name}" unless methods.one?
    methods.first.overloads.map(&:method_type)
  end

  def self.verify_create(members, name, kind)
    methods = definition(members, :create!, kind).map(&:to_s).sort
    attrs = "::#{name}::create_attributes"
    expected = ["(?#{attrs}) -> ::#{name}", "(::Array[#{attrs}]) -> ::Array[::#{name}]"].sort
    raise "Changed create! contract" unless methods == expected
  end

  def self.verify_construct(members, name, parameters)
    methods = definition(members, :initialize, :instance).map(&:to_s)
    block = "?{ (::#{name}) -> void }"
    expected = ["(?::#{name}::create_attributes) #{block} -> void"]
    expected << "(::ActionController::Parameters) #{block} -> void" if parameters
    raise "Changed new contract" unless methods == expected
  end

  # A column writer takes and gives back the type of its create_attributes
  # field, and exists only where Model.new is typed or a booted copy of the
  # target shows no writer of its own above Active Record.
  def self.verify_writers(members, row)
    writers = row.fetch("writers", [])
    raise "Writers without a typed new or a booted copy" if writers.any? && !row["class_construct"] && !row["writers_booted"]
    writers.each do |column|
      type = row.fetch("fields").fetch(column)
      raise "Changed writer #{column}" unless definition(members, :"#{column}=", :instance).map(&:to_s) == [RBS::Parser.parse_method_type("(#{type}) -> (#{type})").to_s]
    end
  end

  def self.verify_where(members, name, kind)
    methods = definition(members, :where, kind).map(&:to_s)
    expected = ["(::#{name}::query_attributes) -> ::#{name}::_Query", "() -> ::#{name}::_WhereChain",
      "(::String, *untyped) -> ::#{name}::_Query", "(::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> ::#{name}::_Query"]
    raise "Changed where contract" unless methods.sort == expected.sort
  end

  def self.verify_ordered_finders(members, row, kind, order:, last:)
    target = "::#{row.fetch('name')}"
    columns = row.fetch("order_columns")
    if order && columns.any?
      actual = definition(members, :order, kind)
      union = RBS::Parser.parse_type(columns.map { ":#{_1}" }.join(" | "))
      directions = RBS::Parser.parse_type("{ #{columns.map { "?#{_1}: (:asc | :desc)" }.join(', ')} }")
      args = actual.map { _1.type.required_positionals.map(&:type) }
      literal = RBS::Parser.parse_type("::Arel::Nodes::SqlLiteral")
      # The plain strings Rails takes without Arel.sql: a column, with a
      # direction in either case.
      texts = RBS::Parser.parse_type(columns.flat_map { [_1, "#{_1} ASC", "#{_1} DESC", "#{_1} asc", "#{_1} desc"] }.map { "\"#{_1}\"" }.join(" | "))
      unless args == [[union], [directions], [literal], [texts]] && actual.first.type.rest_positionals.type == union &&
          actual[2].type.rest_positionals.nil? && actual.last.type.rest_positionals.type == texts &&
          actual.all? { _1.type.return_type.to_s == "#{target}::_Query" }
        raise "Changed order contract"
      end
    end
    return unless last
    actual = definition(members, :last, kind).map(&:to_s)
    expected = ["(?nil) -> #{target}?", "(::Integer) -> ::Array[#{target}]"]
    raise "Changed last contract" unless actual == expected
  end

  def self.verify_macros(model, declarations)
    declarations.group_by { _1.fetch("kind") }.each do |kind, rows|
      signatures = definition(model, kind.to_sym, :singleton)
      # The untyped overloads keep the library call for declarations no row
      # types; a scope lambda among them may read its target's query.
      loose, typed = signatures.map(&:to_s).partition do
        _1.match?(/\A\(:\w+, \*untyped, \*\*untyped\) \?\{ \(\*untyped\) -> untyped \} -> void\z/) ||
          _1.match?(/\A\(:\w+, \^\(\) \[self: (?:::[A-Z]\w*)+::_Query\] -> untyped, \*\*untyped\) \?\{ \(\*untyped\) -> untyped \} -> void\z/)
      end
      actual = typed.sort
      raise "Untyped declaration hides a typed one" unless (loose.map { _1[/\A\(:(\w+)/, 1] } & rows.map { _1.fetch("name") }).empty?
      expected = rows.map do |row|
        args = [":#{row.fetch('name')}"]
        if row["order"]
          query = "::#{row.fetch('target')}::_Query"
          args << "^() [self: #{query}] -> #{query}"
        end
        args << row.fetch("options") if row["options"]
        block = " { () [self: singleton(::#{row['block_extension']})] -> void }" if row["block_extension"]
        RBS::Parser.parse_method_type("(#{args.join(', ')})#{block} -> void").to_s
      end.sort
      raise "Changed association declaration contract" unless actual == expected
    end
  end

  def self.verify_pluck(members, types, kind)
    return if types.empty?
    actual = definition(members, :pluck, kind).map(&:to_s).sort
    expected = PortableModelQueries.pluck_arms(types).map { RBS::Parser.parse_method_type(_1).to_s }.sort
    raise "Changed pluck result" unless actual == expected
  end

  def self.verify_enum_macros(members, enums)
    return if enums.empty?
    actual = definition(members, :enum, :singleton).map(&:to_s).sort
    expected = enums.map do |row|
      options = row["default"] ? ", default: #{row.fetch('default')}" : ""
      RBS::Parser.parse_method_type("(:#{row.fetch('name')}, #{row.fetch('definition')}#{options}) -> void").to_s
    end.sort
    raise "Changed enum declaration contract" unless actual == expected
  end

  def self.verify_enums(row, members, relation, index)
    enums = row.fetch("enums", [])
    verify_enum_macros(members, enums)
    enums.each_with_index.flat_map do |enum, enum_index|
      field = enum.fetch("name")
      raise "Invalid enum field" unless field.match?(/\A[a-z_][a-z_0-9]*\z/)
      read = definition(members, field.to_sym, :instance)
      raise "Ambiguous enum reader" unless read.one?
      labels = ModelCertificates.labels(read.first.type.return_type)
      mapping = enum.fetch("mapping")
      raise "Changed enum labels" unless mapping.keys.sort == labels.sort
      setter = definition(members, :"#{field}=", :instance).map(&:to_s)
      expected = RBS::Parser.parse_method_type("(#{enum.fetch('write')}) -> void").to_s
      raise "Changed enum writer" unless setter == [expected]
      pluck = definition(relation, :pluck, :instance).map(&:to_s)
      result = RBS::Parser.parse_method_type("(:#{field}) -> ::Array[#{enum.fetch('read')}]").to_s
      raise "Changed enum pluck result" unless pluck.include?(result)
      storage = enum.fetch("storage")
      values = mapping.values
      type = case storage
             when "integer" then "Int" if values.all?(Integer)
             when "string" then "String" if values.all? { _1.is_a?(String) && _1.match?(/\A[a-zA-Z0-9_-]+\z/) }
             end
      raise "Unserializable enum literals" unless type && mapping.keys.all? { _1.match?(/\A[a-z_][a-z_0-9]*\z/) }
      pairs = mapping.map { |label, code| "(#{label.dump}, #{code.inspect})" }.join(", ")
      canonical = mapping.to_a.uniq(&:last).map { |label, code| "(#{label.dump}, #{code.inspect})" }.join(", ")
      typed = "([#{pairs}] : Sigfactory.Enum.MappingOf #{type})"
      ["theorem enum_read_#{index}_#{enum_index} (value : #{type}) : " \
        "Sigfactory.Enum.read value #{typed} = none ∨ ∃ k ∈ #{labels.inspect}, " \
        "Sigfactory.Enum.read value #{typed} = some k := Sigfactory.Enum.covered _ _ (by decide) value",
        "theorem enum_canonical_#{index}_#{enum_index} : " \
        "([#{canonical}] : Sigfactory.Enum.MappingOf #{type}).all " \
        "(fun p => Sigfactory.Enum.read p.2 #{typed} == some p.1) = true := by decide"]
    end
  end

  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    source = report.fetch("observation")
    nominal = source.fetch("single")
    arrays = [source.fetch("array"), source.fetch("association_array")]
    raise "Changed checked model" unless source.values_at("association_single", "rollback_class", "model", "negated") == [nominal] * 4 &&
      arrays.all? { _1 == [nominal, nominal] } && source.values_at("exists", "destroyed", "rollback_persisted") == [[true, false], [true, false], false]
    enum_conformance = source.fetch("enum")
    raise "Changed string enum conformance" unless enum_conformance.slice("ready", "encoded", "legacy", "missing_label") ==
      { "ready" => "ready", "encoded" => "p", "legacy" => [nil], "missing_label" => true }
    integer = enum_conformance.fetch("integer")
    raise "Changed integer enum conformance" unless integer == { "encoded" => 1, "unknown" => [nil],
      "assigned" => "final_stop", "stored" => 20, "reloaded" => "first_stop", "selected" => ["first_stop"],
      "loaded_label" => "final_stop", "negative" => -4,
      "forms" => { "label_string" => true, "label_symbol" => true, "stored_code" => true,
        "cleared" => true, "refused_symbol" => true, "refused_code" => true } }
    observations = [
      "theorem observed_enum_encode : Sigfactory.Enum.queryValue \"packed\" [(\"ready\", \"r\"), (\"packed\", \"p\")] = \"p\" := by decide",
      "theorem observed_enum_legacy : Sigfactory.Enum.read \"legacy\" [(\"ready\", \"r\"), (\"packed\", \"p\")] = none := by decide",
      'theorem observed_integer_unknown : Sigfactory.Enum.read (99 : Int) [("queued", 0), ("dispatched", 1)] = none := by decide',
      'theorem observed_integer_assigned : Sigfactory.Enum.assignedLabel "final_stop" ([("first_stop", 20), ("final_stop", 20)] : Sigfactory.Enum.MappingOf Int) = some "final_stop" := by decide',
      'theorem observed_integer_reloaded : Sigfactory.Enum.read (20 : Int) [("first_stop", 20), ("final_stop", 20)] = some "first_stop" := by decide',
      'theorem observed_stored_code : Sigfactory.Enum.read "r" [("ready", "r"), ("packed", "p")] = some "ready" := by decide',
      "theorem observed_constructor : constructed \"Parcel\" .one = .record \"Parcel\" := by decide",
      "theorem observed_batch : constructed \"Parcel\" (.many 2) = .array [\"Parcel\", \"Parcel\"] := by decide"
    ]
    if report["primary_abstract_class"]
      evidence = source.fetch("primary_abstract_observation")
      flags = %w[same_class abstract registered repeat conflict_preserved]
      raise "Changed primary record conformance" unless source.fetch("primary_abstract_class") && evidence == flags.to_h { [_1, true] }
      method = definition(members(declarations, "::ActiveRecord::Base"), :primary_abstract_class, :singleton)
      raise "Changed primary abstract class signature" unless method.map(&:to_s) == ["() -> self"]
      observations << 'theorem observed_primary_record : registerPrimary none "ApplicationRecord" = .ok "ApplicationRecord" := rfl'
      observations << 'theorem observed_primary_conflict : registerPrimary (some "ApplicationRecord") "OtherRecord" = .error "ApplicationRecord" := primary_registration_preserves_conflict _ _ (by decide)'
    end
    if report["iteration"]
      expected = %w[relation collection empty extra_argument_rejected].to_h { [_1, true] }
      raise "Changed Active Record iteration conformance" unless source.fetch("relation_iteration") && source.fetch("relation_iteration_observation") == expected
      observations << 'theorem observed_iteration (records : List String) : iterateRows records true = .block records records := row_iteration_yields_and_returns_records records'
      observations << 'theorem observed_deferred_iteration (records : List String) : iterateRows records false = .enumerator records := deferred_iteration_retains_records records'
    end
    if report["ordered_finders"]
      expected = PortableOrderedFinders::OBSERVATIONS.to_h { [_1, true] }
      raise "Changed ordered finder conformance" unless source.fetch("ordered_finders") && source.fetch("ordered_finder_observation") == expected
      observations << "theorem observed_last_empty : selectLast ([] : List Nat) none = .single none := last_on_empty"
      observations << "theorem observed_raw_sql_literal (sql : String) : arelSql (.text sql) 0 = .literal sql := plain_sql_is_literal sql"
      observations << "theorem observed_raw_sql_kept (sql : String) (binds : Nat) : arelSql (.literal sql) binds = .literal sql := literal_sql_is_kept sql binds"
      observations << "theorem observed_last_suffix : selectLast ([1, 2, 3] : List Nat) (some 2) = .many [2, 3] := by decide"
    end
    temporals = report.dig("temporal", "fields") || []
    unless temporals.empty?
      expected = PortableTemporal::OBSERVATIONS.to_h { [_1, true] }
      raise "Changed datetime conformance" unless source.fetch("datetime") && source.fetch("datetime_observation") == expected
      zoned = definition(members(declarations, "::ActiveSupport::TimeWithZone"), :to_i, :instance).map(&:to_s)
      raise "Changed epoch type" unless zoned == ["() -> ::Integer"]
      temporals.each do |field|
        reader = definition(members(declarations, "::#{field.fetch('owner')}"), field.fetch("name").to_sym, :instance)
        expected = RBS::Parser.parse_method_type("() -> #{report.dig('temporal', 'type') || PortableTemporal::TYPE}").to_s
        raise "Changed datetime reader type" unless reader.map(&:to_s) == [expected]
      end
      observations << 'theorem observed_datetime_epoch (stored : Option Int) (zoned : Bool) : (decodeDateTime stored zoned).map epochSeconds = stored := datetime_retains_epoch stored zoned'
      if report.dig("temporal", "adapter") == "postgresql"
        raise "Changed Postgres datetime type" unless report.dig("temporal", "type") == PortableTemporal::POSTGRES_TYPE
        observations << 'theorem observed_postgres_datetime (stored : Option Int) (zoned : Bool) : decodePostgresDateTime (stored.map .finite) zoned = (decodeDateTime stored zoned).map .time := postgres_finite_datetime_is_rails_datetime stored zoned'
        observations << 'theorem observed_postgres_infinity (zoned : Bool) : decodePostgresDateTime (some .infinity) zoned = some (.float true) := postgres_infinity_is_float zoned'
        observations << 'theorem observed_postgres_negative_infinity (zoned : Bool) : decodePostgresDateTime (some .negativeInfinity) zoned = some (.float false) := postgres_negative_infinity_is_float zoned'
      end
    end
    if report.fetch("models").any? { _1["class_construct"] }
      expected = %w[record block subclass unknown_rejected unpermitted_rejected permitted writer].to_h { [_1, true] }
      raise "Changed construction conformance" unless source.fetch("construction") && source.fetch("construction_observation") == expected
      observations << "theorem observed_writer_takes_the_field (write : Nat → String → String → Nat) (r : Nat) (k v : String) : assign write r [(k, v)] = write r k v := assign_one write r k v"
      observations << "theorem observed_build_refuses_batches (model : String) (size : Nat) : build model (.many size) = none := build_refuses_batches model size"
    end
    if report.fetch("models").any? { _1.fetch("validations", []).any? }
      expected = PortableValidations::OBSERVATIONS.to_h { [_1, true] }
      raise "Changed built-in validation conformance" unless source.fetch("validation") && source.fetch("validation_observation") == expected
      observations << 'theorem observed_valid_record : validationIssues true 4 4 true false = [] := by decide'
      observations << 'theorem observed_rejected_length : .tooLong ∈ validationIssues true 5 4 true false := excessive_length_is_reported 5 4 (by decide)'
    end
    if report.fetch("models").any? { _1.fetch("factories", []).any? }
      expected = PortableRecordFactories::OBSERVATIONS.to_h { [_1, true] }
      raise "Changed record factory conformance" unless source.fetch("factory_observation") == expected
      observations << 'theorem observed_factory_result (record : String) : factoryResult (some record) true = some record := factory_keeps_created_record record'
      observations << 'theorem observed_factory_failure (record : String) : factoryResult (some record) false = none := failed_association_has_no_factory_result record'
    end
    if report.fetch("models").any? { _1.fetch("string_builders", []).any? }
      expected = PortableStringBuilders::OBSERVATIONS.to_h { [_1, true] }
      raise "Changed string builder conformance" unless source.fetch("string_builder_observation") == expected
      observations << "theorem observed_empty_sample : inferStringBuild (.sample (.alphabet 0)) = none := empty_sample_has_no_string_claim"
    end
    observations + report.fetch("models").each_with_index.flat_map do |row, index|
      name = row.fetch("name")
      raise "Invalid model name" unless name.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/)
      model = members(declarations, "::#{name}")
      relation = members(declarations, "::#{name}::_Query")
      aliases = model.grep(RBS::AST::Declarations::TypeAlias).select { _1.name.to_s == "create_attributes" }
      raise "Changed query record model" unless aliases.one? && aliases.first.type.is_a?(RBS::Types::Record)
      record = aliases.first.type
      actual = record.optional_fields.transform_keys(&:to_s).transform_values(&:to_s)
      raise "Changed create fields" unless record.fields.empty? && actual == row.fetch("fields")
      query_aliases = model.grep(RBS::AST::Declarations::TypeAlias).select { _1.name.to_s == "query_attributes" }
      values = source["where_values"]
      expected_query = row.fetch("query_types").map { |key, type|
        arms = row.fetch("where_associations").include?(key) ? PortableModelQueries.where_association(type, values) : PortableModelQueries.where_column(type, values)
        "?#{key}: #{arms}"
      }.join(", ")
      # A column with no type, or a belongs_to with no target, names a
      # condition whose value stays untyped.
      loose = row.fetch("loose_query_keys", [])
      raise "Changed loose query keys" if loose.any? { row.fetch("query_types").key?(_1) || !_1.match?(/\A[a-z_]\w*\z/) }
      expected_query = [expected_query, *loose.map { "?#{_1}: untyped" }].reject(&:empty?).join(", ")
      raise "Changed symbol create fields" unless
        row.fetch("fields").none? { _2 == "::String? | ::Symbol" } || source.dig("keyed_queries", "symbol_write")
      raise "Changed symbol query types" unless
        (row.fetch("query_types").none? { _2 == "::String? | ::Symbol" } || source.dig("keyed_queries", "symbol"))
      if (table = row["table_key"])
        raise "Changed table key query" unless source.dig("keyed_queries", "table") && source.dig("keyed_queries", "negated_table") && !row.fetch("query_types").key?(table)
        expected_query += ", ?#{table}: { #{expected_query} }"
      end
      expected_type = RBS::Parser.parse_type("{ #{expected_query} }")
      raise "Changed query fields" unless query_aliases.one? && query_aliases.first.type == expected_type
      verify_macros(model, row.fetch("macros"))
      indexed = definition(model, :[], :instance).map(&:to_s)
      unless indexed.empty?
        readers = row.fetch("pluck_types").map { |field, type| RBS::Parser.parse_method_type("(:#{field}) -> (#{type})").to_s }
        raise "Changed attribute index" unless source.dig("keyed_queries", "index") && indexed.last == "(::Symbol | ::String) -> untyped" &&
          (readers - indexed).empty?
      end
      validations = row.fetch("validations", [])
      if validations.any?
        expected = validations.map { RBS::Parser.parse_method_type(PortableValidations.method_type(_1)).to_s }.uniq
        validator_types = definition(model, :validates, :singleton).map(&:to_s)
        raise "Changed validation declaration" unless validator_types == expected
      end
      row.fetch("factories", []).each do |factory|
        type = definition(model, factory.fetch("name").to_sym, :singleton).map(&:to_s)
        raise "Changed record factory return" unless type == ["() -> ::#{name}"]
      end
      builders = row.fetch("string_builders", []).each_with_index.map do |builder, builder_index|
        type = definition(model, builder.fetch("name").to_sym, :singleton).map(&:to_s)
        raise "Changed string builder return" unless type == ["() -> ::String"]
        term = string_build(builder.fetch("tree"))
        "theorem inferred_string_builder_#{index}_#{builder_index} : inferStringBuild #{term} = some .string := by decide"
      end
      singular_proofs = verify_singular(model, row.fetch("macros"), source["singular"], index)
      alias_proofs = verify_attribute_aliases(row, model, source["attribute_alias"], index)
      nested_proofs = verify_nested_attributes(row, model, source["nested_attributes"], index)
      verify_where(model, name, :singleton) if row.fetch("class_where")
      verify_create(model, name, :singleton) if row.fetch("class_create")
      verify_construct(model, name, row.fetch("construct_parameters")) if row["class_construct"]
      verify_writers(model, row)
      verify_where(relation, name, :instance)
      # A column no type is read for plucks untyped values.
      untyped_columns = row.fetch("pluck_untyped", [])
      raise "Changed untyped pluck columns" if untyped_columns.any? { row.fetch("pluck_types").key?(_1) || !_1.match?(/\A[a-z_]\w*\z/) }
      pluck = row.fetch("pluck_types").merge(untyped_columns.to_h { [_1, "untyped"] })
      verify_pluck(relation, pluck, :instance)
      verify_pluck(model, pluck, :singleton) if row.fetch("class_pluck")
      first = definition(relation, :first!, :instance).map(&:to_s)
      raise "Changed first! result" unless first == ["() -> ::#{name}"]
      verify_iteration(relation, name) if report["iteration"]
      if report["ordered_finders"]
        verify_ordered_finders(model, row, :singleton, order: row.fetch("class_order"), last: row.fetch("class_last"))
        verify_ordered_finders(relation, row, :instance, order: true, last: true)
      end
      includes = row.fetch("includes")
      if includes.any?
        typed = definition(relation, :includes, :instance).map(&:to_s)
        expected = RBS::Parser.parse_method_type("((#{includes.join(' | ')})) -> ::#{name}::_Query").to_s
        # The second overload takes several associations, nested ones, and
        # those the contract did not resolve; it gives the same query.
        several = typed[1].to_s
        raise "Changed include contract" unless typed.size == 2 && typed.first == expected &&
          several.end_with?(" -> ::#{name}::_Query") && includes.all? { several.include?(_1) }
      end
      chain = members(declarations, "::#{name}::_WhereChain")
      negation = definition(chain, :not, :instance).map(&:to_s)
      raise "Changed where.not contract" unless negation == ["(::#{name}::query_attributes) -> ::#{name}::_Query", "(::String, *untyped) -> ::#{name}::_Query"]
      if row.fetch("collection")
        collection = members(declarations, "::#{name}::_Rows")
        verify_where(collection, name, :instance)
        verify_create(collection, name, :instance)
        verify_pluck(collection, pluck, :instance)
        verify_iteration(collection, name) if report["iteration"]
        verify_ordered_finders(collection, row, :instance, order: true, last: true) if report["ordered_finders"]
      end
      returned = definition(relation, :destroy_all, :instance).map { _1.type.return_type.to_s }
      raise "Changed query destruction result" unless returned == ["::Array[::#{name}]"]
      enum_proofs = verify_enums(row, model, relation, index)
      ["theorem query_model_#{index} : (whereFields ⟨#{name.dump}, []⟩ #{actual.keys.to_s}).model = #{name.dump} := rfl",
       "theorem query_text_#{index} (sql : String) : (whereText ⟨#{name.dump}, []⟩ sql).model = #{name.dump} := rfl"] +
        enum_proofs + singular_proofs + alias_proofs + nested_proofs + builders +
        (row["class_construct"] ? ["theorem built_model_#{index} : build #{name.dump} .one = some (.record #{name.dump}) := rfl"] : [])
    end
  end

  def self.string_build(tree)
    case tree.first
    when "literal" then "StringBuild.literal"
    when "alphabet", "mapped"
      count = tree.fetch(1)
      raise "Invalid string builder cardinality" unless count.is_a?(Integer) && count >= 0
      child = " #{string_build(tree.fetch(2))}" if tree.first == "mapped"
      "(.#{tree.first} #{count}#{child})"
    when "sample", "join"
      "(.#{tree.first} #{string_build(tree.fetch(1))})"
    else raise "Unknown string builder expression"
    end
  end

  def self.verify_iteration(members, name)
    model = "::#{name}"
    array = "::Array[#{model}]"
    expected = ["() { (#{model}) -> void } -> #{array}", "() -> ::Enumerator[#{model}, #{array}]"]
    actual = definition(members, :each, :instance).map(&:to_s)
    raise "Changed relation iteration result" unless actual == expected
  end

  def self.verify_nested_attributes(row, members, evidence, model_index)
    nested = row.fetch("nested_attributes")
    return [] if nested.empty?
    facts = %w[built_only saved_together update_staged updated constructor unrelated_raises]
    raise "Changed nested attribute conformance" unless evidence == facts.to_h { [_1, true] }
    expected = nested.map { "(:#{_1.fetch('association')}) -> void" }.sort
    actual = definition(members, :accepts_nested_attributes_for, :singleton).map(&:to_s).sort
    raise "Changed nested attribute declaration" unless actual == expected
    nested.each_with_index.map do |nested_row, index|
      field, input, record = nested_row.values_at("field", "input", "record")
      record_types = members.grep(RBS::AST::Declarations::TypeAlias).select { _1.name.to_s == record }
      attributes = nested_row.fetch("columns").map { |key, type| "?#{key}: #{type}" }.join(", ")
      expected = RBS::Parser.parse_type("{ #{attributes} }")
      raise "Changed nested record fields" unless record_types.one? && record_types.first.type == expected
      actual = definition(members, :"#{field}=", :instance).map(&:to_s)
      raise "Changed nested writer contract" unless actual == ["(#{input}) -> void"]
      raise "Changed nested constructor or query contract" unless row.fetch("fields")[field] == input && !row.fetch("query_types").key?(field)
      "theorem nested_edit_#{model_index}_#{index} (owner id : Nat) (children : List NestedChild) (child : NestedChild) " \
        "(found : findNestedChild owner id children = some child) : child.owner = owner ∧ child.id = id := " \
        "nested_edit_retains_owner _ _ _ _ found"
    end
  end

  def self.verify_attribute_aliases(row, members, evidence, model_index)
    aliases = row.fetch("aliases")
    return [] if aliases.empty?
    facts = %w[read setter query sql_pluck loaded_pluck nullable]
    raise "Changed attribute alias conformance" unless evidence.slice(*facts) == facts.to_h { [_1, true] }
    expected = aliases.map { "(:#{_1.fetch('name')}, :#{_1.fetch('column')}) -> void" }.sort
    actual = definition(members, :alias_attribute, :singleton).map(&:to_s).sort
    raise "Changed attribute alias declaration" unless actual == expected
    aliases.each_with_index.flat_map do |alias_row, index|
      name, column = alias_row.values_at("name", "column")
      read = definition(members, name.to_sym, :instance).map(&:to_s)
      canonical = definition(members, column.to_sym, :instance).map(&:to_s)
      written = definition(members, :"#{name}=", :instance).map(&:to_s)
      raise "Changed alias attribute methods" unless read == canonical && read == ["() -> ::String?"] &&
        written == ["(::String?) -> void"]
      %w[fields query_types pluck_types].each do |section|
        attributes = row.fetch(section)
        raise "Changed alias attribute #{section}" unless attributes.fetch(name) == attributes.fetch(column)
      end
      suffix = "#{model_index}_#{index}"
      ["theorem read_alias_#{suffix} (read : String → Option String) : " \
        "read (resolveAlias #{name.dump} #{column.dump} #{name.dump}) = read #{column.dump} := alias_reads_column _ _ read",
        "theorem write_alias_#{suffix} (value : Option String) (row : String → Option String) : " \
        "writeAlias #{name.dump} #{column.dump} value row #{column.dump} = value := alias_writes_column _ _ _ _"]
    end
  end

  def self.verify_singular(members, macros, evidence, model_index)
    macros.select { _1.fetch("kind") == "has_one" }.each_with_index.flat_map do |row, index|
      expected = %w[absent selected owner_filter singular not_last_inserted].to_h { [_1, true] }
      raise "Changed singular association conformance" unless evidence == expected
      target = row.fetch("target")
      type = definition(members, row.fetch("name").to_sym, :instance).map(&:to_s)
      raise "Changed singular association result" unless type == ["() -> ::#{target}?"]
      suffix = "#{model_index}_#{index}"
      ["theorem absent_association_#{suffix} (owner : String) : firstRelated owner [] = none := first_related_empty owner",
        "theorem typed_association_#{suffix} (owner : String) (ordered : List AssociationRow) " \
          "(typed : ∀ row ∈ ordered, row.model = #{target.dump}) (row : AssociationRow) " \
          "(found : firstRelated owner ordered = some row) : row.owner = owner ∧ row.model = #{target.dump} := " \
          "first_related_preserves_owner_and_model _ _ _ typed _ found"]
    end
  end

  def self.verify_through(report, signature)
    rows = report.fetch("through_associations")
    return [] if rows.empty?
    expected = %w[empty direct filtered owner_filter write_blocked deleted].to_h { [_1, true] }
    actual = report.dig("model_queries", "observation", "through")
    raise "Changed through association conformance" unless actual == expected
    declarations = RBS::Parser.parse_signature(signature).last
    models = report.fetch("models").to_h { [_1.fetch("owner"), _1] }
    rows.each_with_index.map do |row, index|
      owner, name, through, bridge, target, collection = row.values_at("owner", "name", "through", "bridge", "target", "interface")
      links = [[owner, through, bridge, row.fetch("bridge_foreign_key")],
        [bridge, name, target, row.fetch("source_foreign_key")]]
      links.each do |from, association, to, key|
        edge = models.fetch(from).fetch("associations").find { _1["name"] == association && _1["type"] }
        raise "Changed through association link" unless edge && !edge["through"] &&
          edge.values_at("kind", "target", "foreign_key") == ["has_many", to, key]
      end
      reader = definition(members(declarations, "::#{owner}"), name.to_sym, :instance).map(&:to_s)
      raise "Changed through reader" unless reader == ["() -> #{collection}"]
      read_methods = members(declarations, collection).grep(RBS::AST::Members::MethodDefinition)
      find = definition(read_methods, :find, :instance).map(&:to_s)
      raise "Changed through collection element" unless find == ["() { (::#{target}) -> boolish } -> ::#{target}?"]
      if row["refined"]
        query = "#{collection}Query"
        chain = "#{collection}WhereChain"
        query_members = members(declarations, query).grep(RBS::AST::Members::MethodDefinition)
        raise "Exposed through write methods" unless ((read_methods + query_members).map(&:name) & %i[create! destroy_all]).empty?
        # A query of the association deletes the rows it selects, as the
        # conformance checks.
        raise "Changed through delete_all" unless
          definition(query_members, :delete_all, :instance).map(&:to_s) == (row["delete_all"] ? ["() -> ::Integer"] : [])
        [read_methods, query_members].each do |methods|
          where = definition(methods, :where, :instance).map(&:to_s)
          first = definition(methods, :first!, :instance).map(&:to_s)
          raise "Changed through query contract" unless first == ["() -> ::#{target}"] &&
            where == ["(::#{target}::query_attributes) -> #{query}", "() -> #{chain}", "(::String, *untyped) -> #{query}",
              "(::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> #{query}"]
        end
        negation = definition(members(declarations, chain), :not, :instance).map(&:to_s)
        raise "Changed through negation" unless negation == ["(::#{target}::query_attributes) -> #{query}", "(::String, *untyped) -> #{query}"]
      end
      "theorem through_row_#{index} (owner : Nat) (bridges : List BridgeRow) (sources : List ThroughRow) (row : ThroughRow) " \
        "(typed : ∀ source ∈ sources, source.model = #{target.dump}) (selected : row ∈ throughRows owner bridges sources) : " \
        "row.model = #{target.dump} ∧ ∃ bridge ∈ bridges, bridge.owner = owner ∧ bridge.id = row.bridgeId := " \
        "through_row_preserves_links _ _ _ _ _ typed selected"
    end
  end

  def self.verify_polymorphic(report, signature)
    rows = report.fetch("polymorphic_associations")
    return [] if rows.empty?
    facts = %w[same_numeric_key inverse_separates_tags target_without_inverse sti_stores_base_tag missing_target
      unknown_tag_raises typed_key_forward typed_key_inverse_misses typed_key_assignment_missing]
    raise "Changed polymorphic conformance" unless report.dig("model_queries", "observation", "polymorphic") ==
      facts.to_h { [_1, true] }
    declarations = RBS::Parser.parse_signature(signature).last
    rows.each_with_index.flat_map do |row, index|
      owner = row.fetch("owner")
      name = row.fetch("name")
      model = members(declarations, "::#{owner}")
      if row["polymorphic"]
        result = definition(model, name.to_sym, :instance).map(&:to_s)
        raise "Changed open polymorphic result" unless result == ["() -> ::ActiveRecord::Base?"]
        []
      elsif row["owner_key_type"]
        readers = model.grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :instance }
        raise "Unverified polymorphic reader" if readers.any? { _1.name.to_s == name }
        ["theorem unencoded_inverse_#{index} (tag : String) (rows : List PolymorphicRow) : " \
          "polymorphicRows tag none rows = [] := missing_encoded_key_matches_no_row _ _"]
      else
        interface = row.fetch("interface")
        result = definition(model, name.to_sym, :instance).map(&:to_s)
        raise "Changed polymorphic collection" unless result == ["() -> #{interface}"]
        found = definition(members(declarations, interface), :find, :instance).map(&:to_s)
        target = "::#{row.fetch('target')}"
        raise "Changed polymorphic collection element" unless found == ["() { (#{target}) -> boolish } -> #{target}?"]
        ["theorem inverse_owner_#{index} (tag : String) (key : Nat) (rows : List PolymorphicRow) " \
          "(row : PolymorphicRow) (selected : row ∈ polymorphicRows tag (some key) rows) : " \
          "row.tag = tag ∧ row.key = key := polymorphic_row_preserves_tag_and_key _ _ _ _ selected"]
      end
    end
  end

  def self.verify_missing_delegation(report, signature)
    rows = report.fetch("missing_delegation")
    return [] if rows.empty?
    evidence = report.dig("model_queries", "observation", "delegation")
    facts = %w[public_reader keyword_forwarding local_precedence absent_raises optional_returns_nil private_raises serialization_excluded]
    raise "Changed missing delegation conformance" unless evidence.slice(*facts) == facts.to_h { [_1, true] }
    declarations = RBS::Parser.parse_signature(signature).last
    rows.each_with_index.flat_map do |row, index|
      owner = members(declarations, "::#{row.fetch('owner')}")
      reader = row.fetch("reader")
      policy = row.fetch("allow_nil")
      options = row["explicit_nil_policy"] ? ", allow_nil: #{policy}" : ""
      declaration = definition(owner, :delegate_missing_to, :singleton).map(&:to_s)
      raise "Changed missing delegation declaration" unless declaration == ["(:#{reader}#{options}) -> void"]
      projected = row.fetch("readers")
      next [] if projected.empty?
      target = members(declarations, "::#{row.fetch('target')}")
      projected.each do |method, type|
        actual = definition(owner, method.to_sym, :instance).map(&:to_s)
        expected = definition(target, method.to_sym, :instance)
        raise "Invalid delegated reader" unless expected.one? && expected.first.to_s.start_with?("() -> ")
        target_type = expected.first.type.return_type
        projected_type = RBS::Parser.parse_method_type("() -> #{type}").to_s
        allowed = if policy && !target_type.is_a?(RBS::Types::Optional)
          RBS::Parser.parse_method_type("() -> (#{target_type})?").to_s
        else
          expected.first.to_s
        end
        raise "Changed delegated result" unless actual == [allowed] && projected_type == allowed
      end
      ["theorem forwarded_reader_#{index} : delegateMissing false true true #{policy} = .forwarded := delegation_forwards_public _",
        "theorem delegate_absence_#{index} : delegateMissing false false false #{policy} = " \
          "#{policy ? '.absentNil' : '.absentError'} := delegation_preserves_nil_policy _"]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  portable = JSON.parse(File.read(File.join(output, "portable.json")))
  report = portable.fetch("model_queries")
  signature = File.read(File.join(output, "model_queries.rbs"))
  lines = ["import ModelQuery", "import Enum", "open Sigfactory.ModelQuery"]
  lines.concat(ModelQueryCertificates.render(report, signature)) if report["observation"]
  lines.concat(ModelQueryCertificates.verify_through(portable, signature))
  lines.concat(ModelQueryCertificates.verify_polymorphic(portable, signature))
  lines.concat(ModelQueryCertificates.verify_missing_delegation(portable, signature))
  File.write(File.join(output, "ModelQueryChecks.lean"), lines.join("\n") + "\n")
end

# frozen_string_literal: true

require "json"
require "rbs"
require_relative "portable_temporal"
require_relative "portable_model_queries"

module ModelQueryCertificates
  def self.members(declarations, owner)
    declarations.select { _1.respond_to?(:members) && _1.name.to_s == owner }.flat_map(&:members)
  end

  def self.definition(members, name, kind)
    methods = members.grep(RBS::AST::Members::MethodDefinition).select { _1.name == name && _1.kind == kind }
    raise "Missing or ambiguous #{kind} #{name}" unless methods.one?
    methods.first.overloads.map(&:method_type)
  end

  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    source = report.fetch("observation")
    nominal = source.fetch("single")
    arrays = [source.fetch("array"), source.fetch("association_array")]
    raise "Changed checked model" unless source.values_at("association_single", "rollback_class", "model", "negated") == [nominal] * 4 &&
      arrays.all? { _1 == [nominal, nominal] } && source.values_at("exists", "destroyed", "rollback_persisted") == [[true, false], [true, false], false]
    observations = [
      "theorem observed_constructor : constructed \"Parcel\" .one = .record \"Parcel\" := by decide",
      "theorem observed_batch : constructed \"Parcel\" (.many 2) = .array [\"Parcel\", \"Parcel\"] := by decide"
    ]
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
    observations + report.fetch("models").each_with_index.flat_map do |row, index|
      name = row.fetch("name")
      raise "Invalid model name" unless name.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/)
      model = members(declarations, "::#{name}")
      raise "Changed symbol create fields" unless
        row.fetch("fields").none? { _2 == "::String? | ::Symbol" } || source.dig("keyed_queries", "symbol_write")
      raise "Changed symbol query types" unless
        (row.fetch("query_types").none? { _2 == "::String? | ::Symbol" } || source.dig("keyed_queries", "symbol"))
      nested_proofs = verify_nested_attributes(row, model, source["nested_attributes"], index)
      ["theorem query_model_#{index} : (whereFields ⟨#{name.dump}, []⟩ #{row.fetch("fields").keys.to_s}).model = #{name.dump} := rfl",
       "theorem query_text_#{index} (sql : String) : (whereText ⟨#{name.dump}, []⟩ sql).model = #{name.dump} := rfl"] +
        nested_proofs
    end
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
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  portable = JSON.parse(File.read(File.join(output, "portable.json")))
  report = portable.fetch("model_queries")
  signature = File.read(File.join(output, "model_queries.rbs"))
  lines = ["import ModelQuery", "open Sigfactory.ModelQuery"]
  lines.concat(ModelQueryCertificates.render(report, signature)) if report["observation"]
  File.write(File.join(output, "ModelQueryChecks.lean"), lines.join("\n") + "\n")
end

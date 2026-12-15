# frozen_string_literal: true

require "json"
require "rbs"

module TypedIdCertificates
  def self.classes(declarations, name)
    declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == "::#{name}" }
  end

  def self.method_type(declarations, name, method)
    candidates = classes(declarations, name).flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).
      select { _1.name.to_s == method && _1.kind == :instance }
    raise "Ambiguous identifier declaration" unless candidates.one? && candidates.first.overloads.one?
    candidates.first.overloads.first.method_type.type.return_type.to_s
  end

  def self.render(report, signature, query_signature)
    declarations = RBS::Parser.parse_signature(signature).last
    queries = RBS::Parser.parse_signature(query_signature).last
    report.fetch("classes").each do |name|
      definitions = classes(declarations, name)
      raise "Changed identifier superclass" unless definitions.one? &&
        definitions.first.super_class.name.to_s == "::TypedId" &&
        definitions.first.super_class.args.map(&:to_s) == ["::Integer"]
    end
    report.fetch("fields").each do |row|
      owner, field, kind, read, input = row.values_at("owner", "field", "nominal", "read", "input")
      raise "Changed identifier reader" unless read == "::#{kind}?" && method_type(declarations, owner, field) == read
      expected = RBS::Parser.parse_type(input)
      klass = classes(queries, owner)
      aliases = klass.flat_map(&:members).grep(RBS::AST::Declarations::TypeAlias)
      creation = aliases.find { _1.name.to_s == "create_attributes" }
      query = aliases.find { _1.name.to_s == "query_attributes" }
      finder = klass.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).
        find { _1.name == :find_by! && _1.kind == :singleton }
      filters = finder.overloads.map { _1.method_type.type.required_keywords[field.to_sym]&.type }.compact
      raise "Changed typed finder input" unless filters == [expected]
      query_input = RBS::Parser.parse_type("#{input} | ::Array[#{input}]")
      # The subqueries contract adds a relation as the last arm of every
      # key and certifies that arm itself; the identifier owns the others.
      queried = query.type.optional_fields.fetch(field.to_sym)
      if queried.is_a?(RBS::Types::Union) && queried.types.last.to_s == "::ActiveRecord::_Subquery"
        queried = RBS::Types::Union.new(types: queried.types[0...-1], location: nil)
      end
      raise "Changed identifier use in queries" unless creation.type.optional_fields.fetch(field.to_sym) == expected &&
        queried == query_input
    end
    report.fetch("readers").each do |row|
      expected = "::Array[::#{row.fetch('nominal')}?]"
      raise "Changed association identifiers" unless method_type(declarations, row.fetch("owner"), row.fetch("method")) == expected
    end
    observation = report.fetch("observation")
    identifiers, owners = observation.values_at("id", "foreign")
    raise "Ambiguous identifier observations" unless identifiers.one? && owners.one?
    id = identifiers.first
    foreign = owners.first
    raise "Mismatched identifier observation" unless observation.fetch("unsaved") == [id, nil] &&
      observation.fetch("selected") == [id] && observation.fetch("found") == [foreign] &&
      observation.fetch("rejected") == [true, true] && observation.fetch("invalid_nil")
    a, b = id.fetch("class").dump, foreign.fetch("class").dump
    i, j = id.fetch("value"), foreign.fetch("value")
    raise "Missing integer payload" unless i.is_a?(Integer) && j.is_a?(Integer)
    ["theorem observed_different_domain : serialize #{b} (.tagged ⟨#{a}, #{i}⟩) = .error () := wrong_domain_rejected _ _ _ (by decide)",
      "theorem observed_same_domain : serialize #{b} (.tagged ⟨#{b}, #{j}⟩) = .ok (some #{j}) := (matching_domain_roundtrip _ _).1",
      "theorem observed_loaded_ids : ([some #{i}, none] : List (Option Int)).map (deserialize #{a}) = [some ⟨#{a}, #{i}⟩, none] := by decide"]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("typed_ids")
  lines = ["import TypedIdentifier", "open Sigfactory.TypedIdentifier"]
  if report["observation"]
    lines.concat(TypedIdCertificates.render(report, File.read(File.join(output, "portable.rbs")), File.read(File.join(output, "model_queries.rbs"))))
  end
  File.write(File.join(output, "TypedIdChecks.lean"), lines.join("\n") + "\n")
end

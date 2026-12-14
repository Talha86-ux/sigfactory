# frozen_string_literal: true

require "json"
require "rbs"
require_relative "../queries/model_query_certificates"

module MoneyCertificates
  RETURNS = { sum: "(::Money | 0)", minimum: "::Money?", maximum: "::Money?" }.freeze

  def self.verify_aggregates(declarations, owner, kind, fields, operations)
    members = ModelQueryCertificates.members(declarations, owner)
    operations.each do |operation|
      actual = ModelQueryCertificates.definition(members, operation, kind).map(&:to_s)
      keys = fields.map { ":#{_1}" }.join(" | ")
      expected = RBS::Parser.parse_method_type("((#{keys})) -> #{RETURNS.fetch(operation)}").to_s
      raise "Changed money aggregate result" unless actual == [expected]
    end
  end

  def self.observed(conformance)
    values = conformance.fetch("values")
    amount = { "kind" => "money" }
    expected = {
      "read" => amount.merge("cents" => 19), "addition" => amount.merge("cents" => 42), "sum" => amount.merge("cents" => 42),
      "empty_sql_sum" => amount.merge("cents" => 0), "contradiction_sum" => amount.merge("cents" => 0),
      "null_relation_sum" => { "kind" => "integer", "value" => 0 }, "maximum" => amount.merge("cents" => 23),
      "minimum" => amount.merge("cents" => 19), "null_relation_maximum" => { "kind" => "nil" },
      "empty_sql_minimum" => { "kind" => "nil" }, "missing_value" => { "kind" => "nil" }
    }
    raise "Unexpected money observations" unless values == expected
    [
      "theorem observed_nonempty : sum (.sql (some #{values.fetch('sum').fetch('cents')})) = .amount ⟨42⟩ := rfl",
      "theorem observed_empty_sql : sum (.sql none) = .amount ⟨#{values.fetch('empty_sql_sum').fetch('cents')}⟩ := rfl",
      "theorem observed_null_relation : sum .noneRelation = .rawZero := rfl",
      "theorem observed_empty_extreme : extreme (.sql none) = none := rfl",
      "theorem observed_addition : (add ⟨19⟩ ⟨23⟩).cents = 42 := rfl"
    ]
  end

  def self.render(portable, signature)
    report = portable.fetch("money")
    declarations = RBS::Parser.parse_signature(signature).last
    fields = report.fetch("fields")
    fields.each do |row|
      name, field = row.values_at("owner", "field")
      model = ModelQueryCertificates.members(declarations, "::#{name}")
      types = ModelQueryCertificates.definition(model, field.to_sym, :instance).map(&:to_s)
      raise "Changed money reader" unless types == ["() -> ::Money?"]
      attributes = model.grep(RBS::AST::Declarations::TypeAlias).find { _1.name.to_s == "create_attributes" }
      raise "Changed money write type" unless attributes.type.optional_fields.fetch(field.to_sym) == RBS::Parser.parse_type("(::Money | ::Integer)?")
    end
    rows = portable.fetch("model_queries").fetch("models")
    fields.group_by { _1.fetch("owner") }.each do |owner, entries|
      row = rows.find { _1.fetch("name") == owner }
      keys = entries.map { _1.fetch("field") }
      raise "Changed money field set" unless keys == row.fetch("money_fields")
      verify_aggregates(declarations, "::#{owner}", :singleton, keys, row.fetch("class_aggregates").map(&:to_sym))
      verify_aggregates(declarations, "::#{owner}::_Query", :instance, keys, RETURNS.keys)
      verify_aggregates(declarations, "::#{owner}::_Rows", :instance, keys, RETURNS.keys) if row.fetch("collection")
    end
    observed(report.fetch("observation"))
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  portable = JSON.parse(File.read(File.join(output, "portable.json")))
  lines = ["import MoneyAggregate", "open Sigfactory.MoneyAggregate"]
  lines.concat(MoneyCertificates.render(portable, File.read(File.join(output, "model_queries.rbs")))) if portable.fetch("money")["observation"]
  File.write(File.join(output, "MoneyChecks.lean"), lines.join("\n") + "\n")
end

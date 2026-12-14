# frozen_string_literal: true

require "json"
require "rbs"
require_relative "../queries/model_query_certificates"

module AssociationExtensionCertificates
  def self.method_types(declarations, owner, name)
    members = ModelQueryCertificates.members(declarations, owner)
    ModelQueryCertificates.definition(members, name.to_sym, :instance)
  end

  def self.read_type(declarations, owner, name)
    methods = method_types(declarations, owner, name)
    raise "Ambiguous extension reader" unless methods.one?
    methods.first.type.return_type
  end

  def self.render(report, signature)
    named = report.fetch("association_extensions")
    blocks = report.fetch("association_blocks")
    rows = named + blocks
    return [] if rows.empty?
    queries = report.fetch("model_queries")
    observed = queries.fetch("observation")
    expected = { "proxy" => "Shelf parcels", "filtered" => "Shelf parcels", "negated" => "Shelf parcels",
      "chained" => "Shelf parcels", "independent" => false, "array" => false }
    raise "Changed extension conformance" if named.any? && observed["extension"] != expected
    expected_block = { "owner" => true, "proxy" => ["Money", 19], "filtered" => ["Money", 19],
      "empty" => ["Money", 0], "none" => 0, "independent" => false }
    raise "Changed association block conformance" if blocks.any? && observed["block_extension"] != expected_block
    declarations = RBS::Parser.parse_signature(signature).last
    rows.each_with_index.flat_map do |row, index|
      owner, name, mod, collection, target = row.values_at("owner", "association", "module", "interface", "target")
      expected = RBS::Parser.parse_type("(#{collection} & ::#{mod})")
      raise "Changed extended collection return" unless read_type(declarations, "::#{owner}", name) == expected
      row.fetch("methods").each do |method|
        actual = read_type(declarations, "::#{mod}", method.fetch("name"))
        raise "Changed extension method" unless actual == RBS::Parser.parse_type(method.fetch("type"))
      end
      money = row["block"] ? verify_block(queries, declarations, row, index) : []
      next money unless row["refined"]
      query = "#{collection}Query"
      chain = "#{collection}WhereChain"
      result = RBS::Parser.parse_type("(#{query} & ::#{mod})")
      plain_collection = ModelQueryCertificates.members(declarations, "::#{target}::_Rows")
      extended_collection = ModelQueryCertificates.members(declarations, collection)
      %i[create! pluck].each do |method|
        plain = ModelQueryCertificates.definition(plain_collection, method, :instance).map(&:to_s)
        typed = ModelQueryCertificates.definition(extended_collection, method, :instance).map(&:to_s)
        raise "Changed underlying collection contract" unless plain == typed
      end
      expected_where = [result, RBS::Parser.parse_type(chain), result, result]
      [collection, query].each do |receiver|
        actual = method_types(declarations, receiver, :where).map { _1.type.return_type }
        raise "Where lost the extension" unless actual == expected_where
      end
      negation = method_types(declarations, chain, :not).map { _1.type.return_type }
      raise "Negation lost the extension" unless negation == [result, result]
      %w[order limit includes].each do |step|
        members = ModelQueryCertificates.members(declarations, query)
        next unless members.grep(RBS::AST::Members::MethodDefinition).any? { _1.name.to_s == step }
        actual = method_types(declarations, query, step)
        raise "Relation step lost the extension" unless actual.all? { _1.type.return_type == result }
      end
      money + ["theorem attached_model_#{index} : (attach ⟨#{target.dump}, []⟩ #{mod.dump}).model = #{target.dump} := rfl",
        "theorem preserved_extension_#{index} : #{mod.dump} ∈ (ordinaryQuery (attach ⟨#{target.dump}, []⟩ #{mod.dump})).extensions :=",
        "  ordinary_query_preserves_attachment _ _"]
    end
  end

  def self.verify_block(queries, declarations, row, index)
    target = row.fetch("target")
    model = queries.fetch("models").find { _1.fetch("name") == target }
    method = row.fetch("methods").first
    column, field, value = method.values_at("column", "field", "value")
    unless model.fetch("money_fields").include?(column) &&
      model.fetch("enums").any? { _1.fetch("name") == field && _1.fetch("mapping").key?(value) }
      raise "Missing query evidence for association block"
    end
    result = "(::Money | 0)"
    key = RBS::Parser.parse_type(":#{column}")
    valid = method_types(declarations, "::#{target}::_Query", :sum).any? do |signature|
      function = signature.type
      argument = function.required_positionals.first&.type
      (argument == key || (argument.is_a?(RBS::Types::Union) && argument.types.include?(key))) &&
        function.return_type == RBS::Parser.parse_type(result)
    end
    raise "Changed association sum result" unless valid && method.fetch("type") == result
    ["theorem block_sql_sum_#{index} (cents : Int) : Sigfactory.MoneyAggregate.sum (.sql (some cents)) = .amount ⟨cents⟩ :=",
      "  Sigfactory.MoneyAggregate.normal_sql_sum_decodes cents",
      "theorem block_empty_sum_#{index} : Sigfactory.MoneyAggregate.sum (.sql none) ≠ Sigfactory.MoneyAggregate.sum .noneRelation :=",
      "  Sigfactory.MoneyAggregate.empty_sql_and_none_have_distinct_sum_types"]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json")))
  result = AssociationExtensionCertificates.render(report, File.read(File.join(output, "model_queries.rbs")))
  File.write(File.join(output, "AssociationExtensionChecks.lean"),
    (["import AssociationExtension", "import MoneyAggregate", "open Sigfactory.AssociationExtension"] + result).join("\n") + "\n")
end

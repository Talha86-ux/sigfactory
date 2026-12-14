# frozen_string_literal: true

require "json"
require "rbs"
require_relative "model_query_certificates"

module NamedScopeCertificates
  def self.methods(declarations, owner, name, kind)
    member = ModelQueryCertificates.members(declarations, owner)
    ModelQueryCertificates.definition(member, name, kind)
  end

  def self.render(report, signature)
    scopes = report.fetch("named_scopes")
    return [] if scopes.empty?
    conformance = report.fetch("model_queries").fetch("observation").fetch("scope")
    raise "Changed scope observation" unless conformance == {
      "scoped" => true, "filtered" => true, "method_owner_anonymous" => true, "independent" => false, "fallback" => true, "chained" => true, "class_method" => true
    }
    declarations = RBS::Parser.parse_signature(signature).last
    scopes.each_with_index.flat_map do |row, index|
      model = row.fetch("owner")
      owner = "::#{model}"
      query = row.fetch("interface")
      if row["plain"]
        params = (["untyped"] * row.fetch("arity")).join(", ")
        expected = ["(#{params}) -> #{owner}::_Query"]
        raise "Changed plain scope" unless query == "#{owner}::_Query" &&
          methods(declarations, owner, row.fetch("name").to_sym, :singleton).map(&:to_s) == expected &&
          methods(declarations, query, row.fetch("name").to_sym, :instance).map(&:to_s) == expected
        next ["theorem plain_scope_#{index} : (execute ⟨#{model.dump}, []⟩ (some ⟨#{model.dump}, []⟩) none).model = #{model.dump} :=",
          "  scope_preserves_body_model _ _ _"]
      end
      raw = methods(declarations, owner, row.fetch("name").to_sym, :singleton).map(&:to_s)
      raise "Changed named scope return" unless raw == ["() -> #{query}"]
      expected_where = [query, "#{query}WhereChain", query, query].map { RBS::Parser.parse_type(_1) }
      typed_where = methods(declarations, query, :where, :instance).map { _1.type.return_type }
      raise "Where lost the named scope" unless typed_where == expected_where
      negation = methods(declarations, "#{query}WhereChain", :not, :instance)
      raise "Negation lost the named scope" unless negation.map { _1.type.return_type.to_s } == [query, query]
      row.fetch("methods").each do |method|
        decoded = methods(declarations, query, method.fetch("name").to_sym, :instance).map(&:to_s)
        raise "Scope method lost its receiver" unless decoded == ["() -> #{query}"]
      end
      proofs = [
        "theorem scoped_model_#{index} : (execute ⟨#{model.dump}, []⟩ (some ⟨#{model.dump}, []⟩) none).model = #{model.dump} :=",
        "  scope_preserves_body_model _ _ _"
      ]
      if row["implementation"]
        name = row.fetch("name").dump
        proofs.concat([
          "theorem scope_extension_#{index} : #{name} ∈ (ordinaryQuery (execute ⟨#{model.dump}, []⟩ (some ⟨#{model.dump}, []⟩) (some #{name}))).extensions :=",
          "  query_keeps_scope_method _ _ _"
        ])
      end
      proofs
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json")))
  lines = ["import NamedScope", "open Sigfactory.AssociationExtension Sigfactory.NamedScope"]
  lines.concat(NamedScopeCertificates.render(report, File.read(File.join(output, "model_queries.rbs"))))
  File.write(File.join(output, "NamedScopeChecks.lean"), lines.join("\n") + "\n")
end

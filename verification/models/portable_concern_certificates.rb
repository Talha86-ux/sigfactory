# frozen_string_literal: true

require_relative "../queries/model_query_certificates"

module PortableConcernCertificates
  def self.alternatives(type)
    case type
    when RBS::Types::Optional then ["nil", *alternatives(type.type)]
    when RBS::Types::Union then type.types.flat_map { alternatives(_1) }
    else [type.to_s]
    end.uniq
  end

  def self.method_type(declarations, owner, name, kind = :instance)
    members = ModelQueryCertificates.members(declarations, owner)
    overloads = ModelQueryCertificates.definition(members, name.to_sym, kind)
    raise "Ambiguous concern contract" unless overloads.one?
    overloads.first
  end

  def self.verify_inherited_queries(declarations, row, observation, index)
    applications = row.fetch("inherited_queries")
    return [] if applications.empty?
    expected = %w[filtered parent_excluded sibling_excluded descendant_loaded direct_loaded decoder_rejects_sibling chained].to_h { [_1, true] }
    raise "Changed STI conformance" unless observation.fetch("inherited_scope") == expected
    applications.each_with_index.map do |(child, root), child_index|
      target = "::#{child}"
      scope = method_type(declarations, target, row.fetch("scope"), :singleton)
      first = method_type(declarations, "#{target}::_Query", :first!)
      raise "Changed inherited scope" unless scope.to_s == "() -> #{target}::_Query" && first.to_s == "() -> #{target}"
      where = ModelQueryCertificates.definition(ModelQueryCertificates.members(declarations, "#{target}::_Query"), :where, :instance)
      common = "::#{root}::query_attributes"
      expected_where = ["(#{common}) -> #{target}::_Query", "() -> #{target}::_WhereChain", "(::String, *untyped) -> #{target}::_Query",
        "(::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> #{target}::_Query"]
      raise "Changed inherited where" unless where.map(&:to_s) == expected_where
      negation = ModelQueryCertificates.definition(ModelQueryCertificates.members(declarations, "#{target}::_WhereChain"), :not, :instance)
      raise "Changed inherited negation" unless negation.map(&:to_s) == ["(#{common}) -> #{target}::_Query", "(::String, *untyped) -> #{target}::_Query"]
      "theorem inherited_record_#{index}_#{child_index} (descendants : List String) (tag : Option String) " \
        "(result : String) (loaded : loadRecord #{child.dump} descendants tag = some result) : " \
        "result = #{child.dump} ∨ result ∈ descendants := loaded_record_is_compatible _ _ _ _ loaded"
    end
  end

  def self.render(report, signature)
    proofs = ["import Concern", "open Sigfactory.Concern"]
    rows = report.fetch("concerns")
    return proofs if rows.empty?
    queries = report.fetch("model_queries")
    evidence = queries.fetch("observation").fetch("concern")
    expected = { "class_methods" => true, "instance_methods" => true, "scopes" => true,
      "unrelated" => false, "translation" => "Array", "interpolation" => "String" }
    raise "Changed Concern conformance" unless evidence.slice(*expected.keys) == expected
    models = queries.fetch("models").to_h { [_1.fetch("name"), _1] }
    declarations = RBS::Parser.parse_signature(signature).last
    rows.each_with_index do |row, index|
      proofs.concat(verify_inherited_queries(declarations, row, queries.fetch("observation"), index))
      name = "::#{row.fetch('name')}"
      prefix = method_type(declarations, "#{name}::ClassMethods", row.fetch("prefix"))
      label = method_type(declarations, name, row.fetch("instance"))
      raise "Changed localized result contract" unless prefix.to_s == "() -> top" && label.to_s == "() -> ::String"
      reader = row.fetch("reader")
      hosts = row.fetch("direct").to_h do |owner|
        scope = method_type(declarations, "::#{owner}", row.fetch("scope"), :singleton)
        raise "Changed scope host" unless scope.to_s == "() -> ::#{owner}::_Query"
        [owner, models.fetch(owner).fetch("pluck_types").fetch(reader)]
      end
      row.fetch("inherited").each do |owner, parent|
        klass = declarations.grep(RBS::AST::Declarations::Class).find { _1.name.to_s == "::#{owner}" && _1.super_class }
        raise "Changed Concern inheritance" unless klass&.super_class&.name&.to_s == "::#{parent}"
        hosts[owner] = hosts.fetch(parent)
      end
      raise "Changed host reader evidence" unless hosts == row.fetch("host_types")
      actual = hosts.values.map { alternatives(RBS::Parser.parse_type(_1)) }
      shared = method_type(declarations, "#{name}::_Record", reader)
      allowed = alternatives(shared.type.return_type)
      raise "Changed shared reader types" unless actual.flatten.uniq.sort == allowed.sort
      tags = allowed.sort.each_with_index.to_h
      readers = actual.map { "some #{_1.map { |kind| tags.fetch(kind) }.inspect}" }.join(", ")
      proofs << "theorem concern_reader_#{index} : safe [#{readers}] #{tags.values.inspect} := (correct _ _).mp (by decide)"
    end
    proofs
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json")))
  signature = File.read(File.join(output, "model_queries.rbs"))
  proof = PortableConcernCertificates.render(report, signature)
  File.write(File.join(output, "PortableConcernChecks.lean"), proof.join("\n") + "\n")
end

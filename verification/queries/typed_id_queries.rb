# frozen_string_literal: true

require "rbs"

# The identifiers in the model queries: what the typed ids contract
# (contracts/gems/activerecord/typed_ids) said of a column, as create!,
# where, and find_by! take it. The contract runs before the schema
# render and sees no query, so the model query stage probes these uses
# at its end, from the contract's report.
#
# Boundary: this file reads the contract's report and the signatures of
# the model queries. It writes nothing.
module TypedIdQueries
  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report && report[:written]
    declared(signature, report)
    fields = report.fetch(:fields)
    foreign = fields.find { _1[:owner] != _1[:nominal].delete_suffix("::Id") }
    return { accepted: 0, rejected: 0 } unless foreign
    target, key, expected = foreign.values_at(:owner, :field, :nominal)
    other = report.fetch(:classes).find { _1 != expected }
    return { accepted: 0, rejected: 0 } unless other
    ruby = <<~RUBY
      class SigfactoryTypedIdProbe
        def direct = ::#{target}.find_by!(#{key}: ::#{expected}[7])
        def batch = ::#{target}.where(#{key}: [::#{expected}[7]]).pluck(:#{key})
        def invalid = ::#{target}.where(#{key}: ::#{other}[7])
        def invalid_batch = ::#{target}.where(#{key}: [::#{other}[7]])
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryTypedIdProbe
        def direct: () -> ::#{target}
        def batch: () -> ::Array[::#{expected}?]
        def invalid: () -> ::#{target}::_Query
        def invalid_batch: () -> ::#{target}::_Query
      end
    RBS
    diagnostics = Pipeline::Chain.measure({ "app/typed_id_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    # where also takes a SQL fragment, so a wrong id matches no overload.
    expected_errors = [4, 5].map { [_1, "Ruby::UnresolvedOverloading"] }
    raise "Unexpected identifier diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected_errors
    { accepted: 2, rejected: expected_errors.size }
  end

  # Each typed column is the identifier, or a number or a digit string,
  # in create!, in find_by!, and in where with a list of them.
  def self.declared(signature, report)
    declarations = RBS::Parser.parse_signature(signature).last
    report.fetch(:fields).each do |row|
      owner, field, input = row.values_at(:owner, :field, :input)
      expected = RBS::Parser.parse_type(input)
      klass = declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == "::#{owner}" }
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
  end
end

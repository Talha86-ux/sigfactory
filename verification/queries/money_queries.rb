# frozen_string_literal: true

require "rbs"
require_relative "model_query_certificates"

# The money columns in the model queries: what the money contract
# (contracts/gems/activerecord/money) said of a column, as create! takes
# it and as sum, minimum, and maximum give it back. The contract runs
# before the schema render and sees no query, so the model query stage
# probes these uses at its end, from the contract's report.
#
# Boundary: this file reads the contract's report, the report of the
# model queries, and their signatures. It writes nothing.
module MoneyQueries
  # What the aggregates of a money column give: an ungrouped sum decodes
  # the SQL result, but a none relation runs no query and gives 0.
  RETURNS = { sum: "(::Money | 0)", minimum: "::Money?", maximum: "::Money?" }.freeze

  def self.probe(signature, report, queries)
    return { accepted: 0, rejected: 0 } unless report && report[:written]
    declared(signature, report, queries)
    row = report.fetch(:fields).first
    owner, column = row.values_at(:owner, :field)
    ruby = <<~RUBY
      class SigfactoryMoneyProbe
        def convert = ::#{owner}.create!(#{column}: 42)
        def total = ::#{owner}.where(#{column}: nil).sum(:#{column})
        def plucked = ::#{owner}.where(#{column}: nil).pluck(:#{column})
        def wrong_total = ::#{owner}.where(#{column}: nil).sum(:#{column})
        def wrong_input = ::#{owner}.create!(#{column}: "42")
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryMoneyProbe
        def convert: () -> ::#{owner}
        def total: () -> (::Money | 0)
        def plucked: () -> ::Array[::Money?]
        def wrong_total: () -> ::Money
        def wrong_input: () -> ::#{owner}
      end
    RBS
    diagnostics = Pipeline::Chain.measure({ "app/money_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [[5, "Ruby::MethodBodyTypeMismatch"], [6, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected money diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end

  # Each money column takes a Money or a number in create!, and the
  # aggregates of the model, its relation, and its collection give the
  # Money back.
  def self.declared(signature, report, queries)
    declarations = RBS::Parser.parse_signature(signature).last
    rows = queries.fetch(:models)
    report.fetch(:fields).group_by { _1.fetch(:owner) }.each do |owner, entries|
      model = ModelQueryCertificates.members(declarations, "::#{owner}")
      creation = model.grep(RBS::AST::Declarations::TypeAlias).find { _1.name.to_s == "create_attributes" }
      entries.each do |entry|
        raise "Changed money write type" unless creation.type.optional_fields.fetch(entry.fetch(:field).to_sym) == RBS::Parser.parse_type(entry.fetch(:input))
      end
      row = rows.find { _1.fetch(:name) == owner }
      keys = entries.map { _1.fetch(:field) }
      raise "Changed money field set" unless keys == row.fetch(:money_fields)
      aggregates(declarations, "::#{owner}", :singleton, keys, row.fetch(:class_aggregates).map(&:to_sym))
      aggregates(declarations, "::#{owner}::_Query", :instance, keys, RETURNS.keys)
      aggregates(declarations, "::#{owner}::_Rows", :instance, keys, RETURNS.keys) if row.fetch(:collection)
    end
  end

  def self.aggregates(declarations, owner, kind, fields, operations)
    members = ModelQueryCertificates.members(declarations, owner)
    keys = fields.map { ":#{_1}" }.join(" | ")
    operations.each do |operation|
      actual = ModelQueryCertificates.definition(members, operation, kind).map(&:to_s)
      expected = RBS::Parser.parse_method_type("((#{keys})) -> #{RETURNS.fetch(operation)}").to_s
      raise "Changed money aggregate result" unless actual == [expected]
    end
  end
end

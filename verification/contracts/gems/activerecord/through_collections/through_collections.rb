# frozen_string_literal: true

# The contract of the relations of a has_many through
# (contracts/gems/activerecord/through_associations): where, where.not,
# order, limit, and includes on the collection give a query of the
# collection, first! gives the target, create! and destroy_all are not
# there, and delete_all on a query gives the count it deleted. It writes
# the collection's interface again from the target's, and a query and a
# where-chain interface of its own.
#
# It runs where the sheets of the models are written and no stage read
# them yet, after the extended collections: the interfaces it writes
# again are the ones the model query stage gave the target.
#
# Boundary: this file reads the signatures before it, the report of the
# through association contract, and the models of the model query stage.
# It loads no gem; what the relations do is what the through association
# contract's conformance saw.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../signatures/replaced_returns"

module Contracts
  class ThroughCollections < Contract
    about "A relation of a has_many through is a query of the collection after where, where.not, order, limit, and includes; it has no create! and no destroy_all, and delete_all gives the count it deleted."
    after "extended_collections"
    assumes "create! on the collection raises and writes nothing, and delete_all on a query deletes the rows it selects, as the conformance of the through association contract saw",
      "The model query stage gives the target's rows, query, and where-chain interfaces"

    COLLECTION_STEPS = %i[where order].freeze
    QUERY_STEPS = %i[where order limit includes].freeze
    CHAIN_STEPS = %i[not].freeze

    def self.write(page)
      through = page.wrote("through_associations") or return
      models = page.report.dig(:model_queries, :models) || []
      rows = through.fetch(:rows).select { |row| models.any? { _1.fetch(:name) == row.fetch(:target) && _1.fetch(:collection) } }
      return page.note(refined: []) if rows.empty?
      declarations = RBS::Parser.parse_signature(page.text).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
      added = rows.map do |row|
        target = "::#{row.fetch(:target)}"
        collection = row.fetch(:interface)
        query = "#{collection}Query"
        chain = "#{collection}WhereChain"
        replacements = { "#{target}::_Query" => query, "#{target}::_WhereChain" => chain }
        collection_methods = ReplacedReturns.members(declarations.fetch("#{target}::_Rows"), replacements, COLLECTION_STEPS,
          excluding: [:create!])
        query_methods = ReplacedReturns.members(declarations.fetch("#{target}::_Query"), replacements, QUERY_STEPS,
          excluding: [:destroy_all])
        chain_methods = ReplacedReturns.members(declarations.fetch("#{target}::_WhereChain"), replacements, CHAIN_STEPS)
        initial = "interface #{collection}\n#{PortableSchema.collection_readers(row.fetch(:target))}end\n"
        page.rewrite do |text|
          text.sub(initial, "interface #{collection}\n#{collection_methods}  def first!: () -> #{target}\nend\n") or
            raise "Missing through association interface #{collection}"
        end
        "interface #{query}\n#{query_methods}  def delete_all: () -> ::Integer\nend\ninterface #{chain}\n#{chain_methods}end\n"
      end
      page.add(added.join)
      page.note(refined: rows.map { _1.merge(refined: true) })
    end

    # On the first collection: first! and a filtered chain give the
    # target, delete_all gives a count, and create! and destroy_all are
    # refused.
    def self.examples(probe, report)
      row = report.fetch("refined").first or return
      owner, name, target = row.values_at("owner", "name", "target")
      probe.accepts "owner.#{name}.first!", owner: "::#{owner}", as: "::#{target}"
      probe.accepts "owner.#{name}.where.not(id: 0).order(:id).limit(1).first!", owner: "::#{owner}", as: "::#{target}"
      probe.accepts "owner.#{name}.where(id: 1).delete_all", owner: "::#{owner}", as: "::Integer"
      probe.refuses "owner.#{name}.create!", owner: "::#{owner}", as: "::#{target}", because: "Ruby::NoMethod"
      probe.refuses "owner.#{name}.where(id: 1).destroy_all", owner: "::#{owner}", as: "::Array[::#{target}]", because: "Ruby::NoMethod"
    end

    # Lean decides, for each collection, that the shape of its written
    # interfaces is the one of the roles put in place: on the collection
    # and on its query, first! gives the target and where gives the query
    # or the where-chain; not gives the query; delete_all gives a count;
    # and no method writes through the association. It is no theorem about
    # the application's names: `roles` names the target, the query, and
    # the where-chain by one letter each, because the kernel compares a
    # long name one character at a time (about 1.5 seconds a collection
    # with an owner name of 100 characters).
    def self.certify(lean, report, signatures)
      report.fetch("refined").each do |row|
        owner, name, collection, target = row.values_at("owner", "name", "interface", "target")
        query = "#{collection}Query"
        chain = "#{collection}WhereChain"
        roles = roles("::#{target}", query, chain)
        strings = ->(list) { lean.list(list.map { lean.string(roles.(_1)) }) }
        firsts, wheres = %w[first! where].map { |method| lean.list([collection, query].map { strings.(signatures.overloads(_1, method)) }) }
        writes = [collection, query].product(%w[create! destroy_all]).filter_map do |receiver, method|
          method unless signatures.methods(receiver, method).empty?
        end
        # The target's first two forms are the record and the SQL fragment.
        # Each further form names a table and must keep its condition type.
        joined = signatures.overloads("::#{target}::_WhereChain", "not").drop(2).map do |form|
          form.sub(/ -> #{Regexp.escape("::#{target}::_Query")}\z/) { " -> #{query}" }
        end
        lean.decide "written", firsts, wheres, strings.(joined), strings.(signatures.overloads(chain, "not")),
          strings.(signatures.overloads(query, "delete_all")), strings.(writes), about: "::#{owner}##{name}"
      end
    end

    LETTERS = %w[T Q C].freeze

    # The one place that puts a letter in place of a role's name: each
    # whole type name of a role becomes its own letter, and any other name
    # stays as it is written, so a line that names another model keeps a
    # long name that Lean refuses. Two roles with one name, or a letter
    # that the text already holds as a name, would let two types read as
    # one, so they stop the certificate.
    def self.roles(*names)
      raise "#{names.size} roles for #{LETTERS.size} letters" if names.size > LETTERS.size
      raise "Two roles share a name: #{names.join(', ')}" unless names.uniq.size == names.size
      letters = names.zip(LETTERS).to_h
      pattern = Regexp.union(names.map { /(?<![\w:])#{Regexp.escape(_1)}(?!\w)/ })
      lambda do |text|
        raise "#{text} already names #{LETTERS.join(', ')}" if text.match?(/(?<![\w:])[#{LETTERS.join}](?!\w)/)
        text.gsub(pattern, letters)
      end
    end
  end
end

# frozen_string_literal: true

# The contract of the relations of a has_many collection that a module
# extends (contracts/gems/activerecord/association_extensions): where,
# where.not, order, limit, and includes on the collection give a relation
# that keeps the module, and the methods the collection shares with the
# target's rows stay as they were. It writes the collection's interface
# again from the target's, and a query and a where-chain interface of its
# own. A block's module runs on that collection, so the checker reads the
# block's methods with the module as their self.
#
# It runs where the sheets of the models are written and no stage read
# them yet: the interfaces it writes again are the ones the model query
# stage gave the target.
#
# Boundary: this file reads the signatures before it, the report of the
# association extension contract, and the models of the model query
# stage. It loads no gem; the relation steps that keep the module are
# what the association extension contract's conformance saw.

require "rbs"
require_relative "../../../contract"
require_relative "../../../../signatures/replaced_returns"

module Contracts
  class ExtendedCollections < Contract
    about "A relation of a has_many collection that a module extends keeps the module after where, where.not, order, limit, and includes, and the collection's other methods are the target's."
    after "model_sheets"
    certifies_with "association_extensions", "money"
    assumes "The relation steps keep the modules that extend the collection, as the conformance of the association extension contract saw on the collection, after where, after where.not, and after the steps that follow",
      "The model query stage gives the target's rows, query, and where-chain interfaces"

    # The steps whose every overload gives the extended relation, on the
    # collection, on its query, and on its where-chain.
    COLLECTION_STEPS = %i[where order].freeze
    QUERY_STEPS = %i[where order limit includes].freeze
    CHAIN_STEPS = %i[not].freeze

    def self.write(page)
      extended = page.wrote("association_extensions") or return
      rows = extended.fetch(:named) + extended.fetch(:blocks)
      models = page.report.dig(:model_queries, :models) || []
      targets = rows.to_h { |row| [row, models.find { _1.fetch(:name) == row.fetch(:target) && _1.fetch(:collection) }] }
      rows = rows.select { targets.fetch(_1) }
      return page.note(refined: []) if rows.empty?
      declarations = RBS::Parser.parse_signature(page.text).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
      added = rows.map do |row|
        target = "::#{row.fetch(:target)}"
        collection = row.fetch(:interface)
        query = "#{collection}Query"
        where_chain = "#{collection}WhereChain"
        replacements = { "#{target}::_Query" => "(#{query} & ::#{row.fetch(:module)})", "#{target}::_WhereChain" => where_chain }
        members = ->(interface, steps) { ReplacedReturns.members(declarations.fetch("#{target}::#{interface}"), replacements, steps) }
        initial = "interface #{collection}\n  include #{target}::_Rows\nend\n"
        written = "interface #{collection}\n#{members.("_Rows", COLLECTION_STEPS)}end\n"
        page.rewrite { |text| text.sub(initial, written) or raise "Missing association interface #{collection}" }
        "interface #{query}\n#{members.('_Query', QUERY_STEPS)}end\n" \
          "interface #{where_chain}\n#{members.('_WhereChain', CHAIN_STEPS)}end\n"
      end
      page.add(added.join)
      rows.select { _1[:block] }.each { block_self(page, _1) }
      # A target with an id is one the examples can filter by it.
      page.note(refined: rows.map { _1.merge(refined: true, keyed: targets.fetch(_1).fetch(:fields, {}).key?("id")) })
    end

    # The block's `has_many ... do` line says which module its methods
    # are defined in, so the checker reads them with the collection as
    # their self.
    def self.block_self(page, row)
      path, line = row.values_at(:path, :line)
      written = page.files.fetch(path).lines.fetch(line - 1)
      raise "#{path}:#{line} holds a note already" unless page.takes_note?(path, line, after: written.rstrip.bytesize)
      page.annotate(path, line, "# @implements ::#{row.fetch(:module)}")
    end

    # On the first collection of each kind, a named module and a block,
    # whose target has an id: the module's method answers on the
    # collection, after where, and after where.not and the steps that
    # follow; create! gives the target; and the method is refused on a
    # query of the target that starts elsewhere.
    def self.examples(probe, report)
      rows = report.fetch("refined").select { _1["keyed"] }.group_by { _1["block"] || false }.values.map(&:first)
      rows.each do |row|
        owner, association, target = row.values_at("owner", "association", "target")
        method, type = row.fetch("methods").first.values_at("name", "type")
        probe.accepts "owner.#{association}.#{method}", owner: "::#{owner}", as: type
        probe.accepts "owner.#{association}.where(id: 1).#{method}", owner: "::#{owner}", as: type
        probe.accepts "owner.#{association}.where.not(id: 1).order(:id).limit(1).#{method}", owner: "::#{owner}", as: type
        probe.accepts "owner.#{association}.create!", owner: "::#{owner}", as: "::#{target}"
        probe.refuses "::#{target}.where(id: 1).#{method}", as: type, because: "Ruby::NoMethod"
      end
    end

    # The collection keeps the target's create! and pluck; where on the
    # collection and on its query gives the extended relation, or the
    # where-chain with no argument; where.not gives the extended relation;
    # and the other steps of the query give it too. The model of the
    # other contract proves that an ordinary step keeps the module.
    #
    # A block's method sums a money column on the collection, which runs
    # the target's query: sum of that column there gives what the method
    # is declared to give, and the money model proves that a SQL sum
    # decodes to an amount and that none gives another value.
    def self.certify(lean, report, signatures)
      report.fetch("refined").each do |row|
        owner, association, mod, collection, target = row.values_at("owner", "association", "module", "interface", "target")
        query = "#{collection}Query"
        chain = "#{collection}WhereChain"
        result = "#{query} & ::#{mod}"
        kept = %i[create! pluck].map do |name|
          lean.tuple(lean.list(signatures.overloads("::#{target}::_Rows", name).map { lean.string(_1) }),
            lean.list(signatures.overloads(collection, name).map { lean.string(_1) }))
        end
        wheres = [collection, query].map do |receiver|
          lean.list(signatures.methods(receiver, :where).flat_map(&:overloads).map { lean.string(_1.method_type.type.return_type.to_s) })
        end
        # The target may also take conditions under joined table names.
        # Compare every parameter list before checking the new return types.
        inputs = ["::#{target}::_WhereChain", chain].map do |receiver|
          lean.list(signatures.methods(receiver, :not).flat_map(&:overloads).map { lean.string(_1.method_type.type.param_to_s) })
        end
        negation = lean.list(signatures.methods(chain, :not).flat_map(&:overloads).map { lean.string(_1.method_type.type.return_type.to_s) })
        steps = %i[order limit includes].filter_map do |name|
          returns = signatures.methods(query, name).flat_map(&:overloads).map { _1.method_type.type.return_type.to_s }
          lean.list(returns.map { lean.string(_1) }) unless returns.empty?
        end
        lean.decide "kept", lean.string(result), lean.string(chain), lean.list(kept), lean.list(wheres), *inputs, negation, lean.list(steps),
          about: "#{owner}##{association}"
        relation = "(#{lean.of('association_extensions', 'attach')} ⟨#{lean.word(target)}, []⟩ #{lean.word(mod)})"
        lean.state "#{lean.word(mod)} ∈ (#{lean.of('association_extensions', 'ordinaryQuery')} #{relation}).extensions",
          by: "#{lean.of('association_extensions', 'ordinary_query_preserves_attachment')} _ _", about: "#{owner}##{association} keeps #{mod}"
        sums(lean, row, signatures) if row["block"]
      end
    end

    def self.sums(lean, row, signatures)
      method = row.fetch("methods").first
      overloads = signatures.methods("::#{row.fetch('target')}::_Query", :sum).flat_map(&:overloads).map do |overload|
        function = overload.method_type.type
        argument = function.required_positionals.first&.type
        accepted = argument.is_a?(RBS::Types::Union) ? argument.types : [argument].compact
        lean.tuple(lean.list(accepted.map { lean.string(_1.to_s) }), lean.string(function.return_type.to_s))
      end
      lean.decide "sums", lean.string(":#{method.fetch('column')}"), lean.string(RBS::Parser.parse_type(method.fetch("type")).to_s),
        lean.list(overloads), about: "#{row.fetch('module')}##{method.fetch('name')}"
      sum = lean.of("money", "sum")
      lean.state "∀ cents : Int, #{sum} (.sql (some cents)) = .amount ⟨cents⟩", by: lean.of("money", "normal_sql_sum_decodes"),
        about: "a SQL sum of #{method.fetch('column')} decodes to an amount"
      lean.state "#{sum} (.sql none) ≠ #{sum} .noneRelation", by: lean.of("money", "empty_sql_and_none_have_distinct_sum_types"),
        about: "none gives another value than an empty SQL sum"
    end
  end
end

# frozen_string_literal: true

# The contract of named scopes: `scope :name, -> { ... }` in a model. A
# scope gives the model's query on the class and on the query; a scope
# whose body is one nil filter of the model's columns, with an extension
# block of ordering methods, gives a narrowed query interface of its own,
# and the line of the block gets an `@implements` note. README.md beside
# this file says what it stands on.
#
# Boundary: this file reads the models' files, the model rows and the
# scope facts that the model query stage put in the report, and the
# signatures that stage wrote, and changes those signatures. It loads no
# gem.

require "digest"
require "prism"
require_relative "../../../contract"
require_relative "../../../../models/portable_schema"
require_relative "../../../../signatures/replaced_returns"
require_relative "../../../../queries/portable_model_queries"
# The Prism helpers that the concern and singular association stages share.
require_relative "../../../../queries/portable_named_scopes"
require_relative "../../../../application/portable_includers"

module Contracts
  class NamedScopes < Contract
    about "Named scopes of a model: each gives the model's query on the class and on the query, and a nil filter with an extension block of ordering methods gives a narrowed query."
    after "queried"

    # A scope of a concern's `included do` is its one host's own, because
    # Active Support runs that block on the class that includes the
    # concern. Without this line the contract reads class bodies alone.
    stands_on "activesupport", { "lib/active_support/concern.rb" => [
      "base.class_eval(&@_included_block) if instance_variable_defined?(:@_included_block)"
    ] }, part: :included
    at_run_time "the included block a concern keeps", free: "the block is the one the concern's own source writes, which the contract reads, and it runs on the one class that includes the concern"
    # The concerns contract's conformance includes a concern whose
    # included block installs a scope, and reads that scope on each host.
    observed_by "concerns_conformance"

    assumes "The scope facts (scope, reserved_relation_methods) are the model query stage's: its marker lines and its conformance stand for them",
      "A scope's lambda runs on the model's relation and a nil body gives that relation back",
      "The methods of an extension block are added to the relation the scope gives"

    # What the model query conformance saw a scope do. The certificate
    # holds the run to it.
    OBSERVED = {
      "scoped" => true, "filtered" => true, "method_owner_anonymous" => true, "independent" => false,
      "fallback" => true, "chained" => true, "class_method" => true
    }.freeze

    def self.write(page)
      queries = page.report.fetch(:model_queries)
      observation = queries.fetch(:observation, {})
      rows = scan(page.files, queries.fetch(:models, []), observation, included: page.part?(:included)) do |path, line, after|
        page.takes_note?(path, line, after:)
      end
      page.note(rows:, scope: observation["scope"])
      return if rows.empty?
      declarations = RBS::Parser.parse_signature(page.text).last.grep(RBS::AST::Declarations::Interface).to_h { [_1.name.to_s, _1] }
      rbs = page.text.dup
      added = +""
      rows.group_by { _1.fetch(:owner) }.each do |owner, scopes|
        target = "::#{owner}"
        commands = []
        readers = []
        plain = scopes.select { _1[:plain] }.map do |row|
          params = (["untyped"] * row.fetch(:arity)).join(", ")
          commands << "(:#{row.fetch(:name)}, ^(#{params}) [self: #{target}::_Query] -> #{target}::_Query) -> void"
          readers << "  def self.#{row.fetch(:name)}: (#{params}) -> #{target}::_Query\n"
          "  def #{row.fetch(:name)}: (#{params}) -> #{target}::_Query\n"
        end
        PortableModelQueries.add_methods(rbs, "interface #{target}::_Query", plain.join) if plain.any?
        scopes.reject { _1[:plain] }.each do |row|
          name = row.fetch(:name)
          query = row.fetch(:interface)
          chain = "#{query}WhereChain"
          methods = row.fetch(:methods)
          commands << "(:#{name}, ^() [self: #{target}::_Query] -> #{target}::_Query)"
          if row[:implementation]
            commands[-1] += " { () [self: singleton(#{row[:implementation]})] -> void }"
            impl = methods.map { "  def #{_1.fetch(:name)}: () -> #{target}::_Query\n" }.join
            added << "module #{row[:implementation]} : #{target}::_Query\n#{impl}end\n"
            page.annotate(row.fetch(:path), row.fetch(:line), "# @implements #{row[:implementation]}")
          end
          commands[-1] += " -> void"
          readers << "  def self.#{name}: () -> #{query}\n"
          replacements = { "#{target}::_Query" => query, "#{target}::_WhereChain" => chain }
          ordinary = ReplacedReturns.members(declarations.fetch("#{target}::_Query"), replacements, %i[where order limit includes])
          negation = ReplacedReturns.members(declarations.fetch("#{target}::_WhereChain"), replacements, [:not])
          extension = methods.map { "  def #{_1.fetch(:name)}: () -> #{query}\n" }.join
          added << "interface #{query}\n#{ordinary}#{extension}end\ninterface #{chain}\n#{negation}end\n"
        end
        PortableModelQueries.add_methods(rbs, PortableSchema.header(rbs, target),
          "  def self.scope: #{commands.join("\n    | ")}\n#{readers.join}")
      end
      # The readers and the scope overloads go inside the class and the
      # query interface that the model queries declared; the narrowed
      # interfaces and the extension modules are new, and follow.
      page.rewrite { rbs }
      page.add(added)
    end

    # A scope with an ordering method narrows the query; the same method
    # on the model's plain query is no method.
    def self.examples(probe, report)
      row = report.fetch("rows").find { _1.fetch("methods").any? } or return
      owner, name, query = row.values_at("owner", "name", "interface")
      method = row.fetch("methods").first.fetch("name")
      field = row.fetch("filter").fetch("fields").first
      probe.accepts "::#{owner}.#{name}.where(#{field}: nil).#{method}", as: query
      probe.accepts "::#{owner}.#{name}.#{method}.count", as: "::Integer"
      probe.refuses "::#{owner}.where(#{field}: nil).#{method}", as: query, because: "Ruby::NoMethod"
    end

    # The model of each scope that the signatures give is the model of the
    # scope's body, and a scope with an extension block keeps the block's
    # methods on its query. The written readers are checked first.
    def self.certify(lean, report, signatures)
      raise "Changed scope observation" unless report.fetch("scope") == OBSERVED
      report.fetch("rows").each do |row|
        model = row.fetch("owner")
        owner = "::#{model}"
        query = row.fetch("interface")
        relation = "⟨#{model.dump}, []⟩"
        if row["plain"]
          params = (["untyped"] * row.fetch("arity")).join(", ")
          expected = ["(#{params}) -> #{owner}::_Query"]
          raise "Changed plain scope" unless query == "#{owner}::_Query" &&
            overloads(signatures, owner, row.fetch("name"), :singleton).map(&:to_s) == expected &&
            overloads(signatures, query, row.fetch("name"), :instance).map(&:to_s) == expected
          lean.state "(execute #{relation} (some #{relation}) none).model = #{model.dump}", by: "scope_preserves_body_model _ _ _",
            about: "The plain scope #{row.fetch('name')} of #{model} gives a relation of #{model}."
          next
        end
        raise "Changed named scope return" unless overloads(signatures, owner, row.fetch("name"), :singleton).map(&:to_s) == ["() -> #{query}"]
        expected_where = [query, "#{query}WhereChain", query, query].map { RBS::Parser.parse_type(_1) }
        raise "Where lost the named scope" unless overloads(signatures, query, "where", :instance).map { _1.type.return_type } == expected_where
        negation = overloads(signatures, "#{query}WhereChain", "not", :instance)
        original = overloads(signatures, "#{owner}::_WhereChain", "not", :instance)
        raise "Negation lost the named scope" unless original.size >= 2 && negation.size == original.size &&
          negation.zip(original).all? { |copy, source| copy.type.return_type.to_s == query && copy.type.param_to_s == source.type.param_to_s }
        row.fetch("methods").each do |method|
          raise "Scope method lost its receiver" unless overloads(signatures, query, method.fetch("name"), :instance).map(&:to_s) == ["() -> #{query}"]
        end
        lean.state "(execute #{relation} (some #{relation}) none).model = #{model.dump}", by: "scope_preserves_body_model _ _ _",
          about: "The scope #{row.fetch('name')} of #{model} gives a relation of #{model}."
        next unless row["implementation"]
        name = row.fetch("name").dump
        lean.state "#{name} ∈ (ordinaryQuery (execute #{relation} (some #{relation}) (some #{name}))).extensions",
          by: "query_keeps_scope_method _ _ _", about: "The query of #{model}.#{row.fetch('name')} keeps the methods of its block."
      end
    end

    class << self
      # The overloads of the one declaration of a method; a second
      # declaration would be a reader this contract did not write.
      def overloads(signatures, owner, name, kind)
        methods = signatures.methods(owner, name, kind:)
        raise "Missing or ambiguous #{kind} #{name} of #{owner}" unless methods.one?
        methods.first.overloads.map(&:method_type)
      end

      # The scopes of each model, or none of a model with a scope this
      # contract does not read, so a model's scopes are typed all or none.
      # The block says whether the line of an extension block can take
      # the note, after the column of its `do`.
      def scan(files, models, evidence, included: false, &takes_note)
        return [] unless evidence["scope"]
        groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
        reserved = evidence.fetch("reserved_relation_methods")
        hosted = included ? concern_scopes(files, models.to_set { _1.fetch(:name) }) : {}
        models.flat_map do |model|
          owner = model.fetch(:name)
          path, node = groups.fetch(owner).first
          statements = node.body&.body || []
          calls = statements.grep(Prism::CallNode).select { _1.name == :scope && !_1.receiver }.map { [path, _1] }
          calls.concat(hosted.fetch(owner, []))
          fields = model.fetch(:query_types)
          methods = statements.grep(Prism::DefNode).map { _1.name.to_s }
          rows = calls.filter_map do |site, call|
            scope(call, owner, fields, model.fetch(:order_columns), reserved + methods)&.merge(path: site)
          end
          rows = rows.group_by { _1.fetch(:name) }.values.select(&:one?).flatten
          rows.reject! do |row|
            next false unless row[:implementation]
            line = files.fetch(row.fetch(:path)).lines.fetch(row.fetch(:line) - 1).rstrip
            !line.end_with?(" do") || !takes_note.call(row.fetch(:path), row.fetch(:line), line.bytesize)
          end
          next [] unless rows.size == calls.size
          rows.map { _1.merge(sha256: Digest::SHA256.hexdigest(files.fetch(_1.fetch(:path)))) }
        end
      end

      # The scope calls of each concern that one model alone includes, by
      # that model. Active Support runs a concern's `included do` block on
      # the class that includes it, so with one such class a scope there is
      # that class's own, as if its class body held the call. A concern
      # that several classes include runs the block on each of them, and
      # one that some code mixes in where the outline does not see it may
      # run it elsewhere: neither gives its scopes here.
      def concern_scopes(files, models)
        sources = files.select { |path, _| path.end_with?(".rb") }
        sole = PortableIncluders.sole_includers(sources, models, PortableIncluders.mixed_elsewhere(sources))
        found = Hash.new { |hash, key| hash[key] = [] }
        sources.each do |path, text|
          concern_modules(Prism.parse(text).value).each do |name, node|
            owner = sole[name] or next
            included = (node.body&.body || []).select { included_block?(_1) }
            next unless included.one?
            body = included.first.block.body
            statements = body.is_a?(Prism::StatementsNode) ? body.body : []
            found[owner].concat(statements.grep(Prism::CallNode).select { _1.name == :scope && !_1.receiver }.map { [path, _1] })
          end
        end
        found
      end

      # The modules a text defines that extend ActiveSupport::Concern in
      # their body, by full name, through the nesting they are written in.
      def concern_modules(node, nesting = [])
        (node.is_a?(Prism::ProgramNode) ? node.statements.body : node.body&.body || []).flat_map do |child|
          next [] unless child.is_a?(Prism::ModuleNode) || child.is_a?(Prism::ClassNode)
          path = child.constant_path.slice.delete_prefix("::")
          next [] unless path.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/)
          name = [*nesting, path].join("::")
          own = child.is_a?(Prism::ModuleNode) && (child.body&.body || []).any? do
            _1.is_a?(Prism::CallNode) && _1.slice.delete_prefix("::") == "extend ActiveSupport::Concern"
          end
          [*(own ? [[name, child]] : []), *concern_modules(child, [*nesting, path])]
        end
      end

      def included_block?(node)
        node.is_a?(Prism::CallNode) && node.name == :included && !node.receiver && !node.arguments &&
          node.block.is_a?(Prism::BlockNode) && !node.block.parameters
      end

      def scope(call, owner, fields, columns, reserved)
        args = call.arguments&.arguments
        return unless !call.receiver && !call.safe_navigation? && args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
        name = args.first.unescaped
        return if reserved.include?(name) || !name.match?(PortableSchema::IDENT)
        body = args.last
        return unless body.is_a?(Prism::LambdaNode)
        arity = plain_arity(body)
        # Any other block-less lambda is a plain scope: Rails runs its body on
        # the model's relation, so the body is checked as returning the model's
        # query, and the scope gives that query back on the class and on it.
        plain = { owner:, name:, line: call.location.start_line, filter: nil, methods: [], plain: true,
          arity:, interface: "::#{owner}::_Query", implementation: nil } if arity && !call.block
        return plain if body.parameters
        filter = conditions(PortableNamedScopes.single(body.body), fields) or return plain
        extension = sort_methods(call.block, columns, reserved) or return plain
        stem = name.split("_").map(&:capitalize).join
        { owner:, name:, line: call.location.start_line, filter:, methods: extension,
          interface: "::#{owner}::_#{stem}Scope", implementation: ("::#{owner}::#{stem}Extension" if call.block) }
      end

      def conditions(node, fields)
        if PortableNamedScopes.implicit_call?(node, :where)
          entries = PortableNamedScopes.keywords(node)
          operation = "where"
        elsif node.is_a?(Prism::CallNode) && !node.block && node.name == :not && !node.safe_navigation? &&
            PortableNamedScopes.implicit_call?(node.receiver, :where) && !node.receiver.arguments
          entries = PortableNamedScopes.keywords(node)
          operation = "where.not"
        end
        return unless entries && entries.keys.all? { fields.key?(_1) } && entries.values.all?(Prism::NilNode)
        { operation:, fields: entries.keys }
      end

      def sort_methods(block, columns, reserved)
        return [] unless block
        return unless block.is_a?(Prism::BlockNode) && !block.parameters && block.body.is_a?(Prism::StatementsNode)
        methods = block.body.body.map do |method|
          return unless method.is_a?(Prism::DefNode) && !method.receiver && !method.parameters
          name = method.name.to_s
          return if reserved.include?(name) || !name.match?(PortableSchema::IDENT)
          call = PortableNamedScopes.single(method.body)
          return unless PortableNamedScopes.implicit_call?(call, :order)
          order = PortableNamedScopes.keywords(call)
          return unless order && (order.keys - columns).empty? &&
            order.values.all? { _1.is_a?(Prism::SymbolNode) && %w[asc desc].include?(_1.unescaped) }
          { name:, order: order.transform_values(&:unescaped), line: method.location.start_line }
        end
        methods if methods.any? && methods.uniq { _1.fetch(:name) }.size == methods.size
      end

      # The number of required positional parameters of a scope's lambda, or nil
      # when it takes any other kind, which this contract does not type.
      def plain_arity(body)
        return 0 unless body.parameters
        params = body.parameters.is_a?(Prism::BlockParametersNode) ? body.parameters.parameters : nil
        return unless params && body.parameters.locals.empty?
        return unless params.optionals.empty? && !params.rest && params.posts.empty? && params.keywords.empty? &&
          !params.keyword_rest && !params.block && params.requireds.all?(Prism::RequiredParameterNode)
        params.requireds.size
      end
    end
  end
end

# frozen_string_literal: true

require "digest"
require_relative "../../../contract"
require_relative "../../../../queries/portable_named_scopes"
require_relative "../../../../queries/portable_model_queries"

# The contract of a has_one reader: a model that says `has_one :name`,
# with no option but a literal `class_name:` and no scope but an order by
# literal columns, reads the one record of the other model that holds its
# key, or nil. README.md beside this file says what it stands on.
#
# It runs before the schema render: it gives the scan's has_one readers
# their types with the words of the scanned model, and the render writes
# them.
#
# Boundary: this file reads the models' class bodies and the scan's
# columns and associations. It loads no gem;
# singular_associations_conformance.rb runs the reader on the bundle's
# own Active Record.

module Contracts
  class SingularAssociations < Contract
    about "A has_one with no options but a literal class name, and no scope but an order by literal columns, reads the first record of the other model that holds the owner's key, or nil."
    # The association extensions run at the place before, and the through
    # associations read the has_one readers this contract types.
    after "association_extensions"

    stands_on "activerecord",
      "lib/active_record/associations.rb" => ["def has_one(name, scope = nil, **options)"],
      "lib/active_record/reflection.rb" => ["class HasOneReflection < AssociationReflection # :nodoc:",
        "Associations::HasOneAssociation"],
      "lib/active_record/associations/singular_association.rb" => ["def reader", "super.then(&:first)"],
      "lib/active_record/associations/has_one_association.rb" => ["class HasOneAssociation < SingularAssociation # :nodoc:"]
    at_run_time "owner", :argument
    # It reads has_one on tables of its own in memory.
    observed_by "singular_associations_conformance"
    assumes "Conventional constant resolution and foreign keys", "Standard association dispatch",
      "Database scope ordering with no additional order for ties"

    # What the conformance must have seen for the readers to stand.
    SEEN = %i[absent selected owner_filter singular not_last_inserted].to_h { [_1, true] }.freeze

    def self.write(page)
      model_files = page.files.select { |path, _| path.start_with?("app/models/") }
      candidates = page.models.flat_map do |model|
        model.associations.filter_map do |reader|
          next unless reader.kind == :has_one && reader.left == "unsupported options"
          options = contract(reader.call) or next
          [model, reader, options]
        end
      end
      return page.note(rows: []) if candidates.empty?
      page.observed(**SEEN)
      by_name = page.models.to_h { [_1.name, _1] }
      rows = candidates.filter_map do |model, reader, options|
        verified = reader.allowing(singular: options)
        target = by_name[verified[:target]] or next
        next if ambiguous_target?(model_files, model.klass, model.name, target.name)
        if options[:order]
          columns = target.columns.map(&:name) & PortableModelQueries.attributes(target.row).keys
          next unless (options.fetch(:order).keys - columns).empty?
        end
        reader.gives(verified.fetch(:type), **verified.except(:type, :reason), **options)
        { owner: model.name, name: reader.name, target: target.name, path: model.path,
          sha256: Digest::SHA256.hexdigest(model.source), **options }
      end
      page.note(rows:)
    end

    # An order by literal columns, each asc or desc.
    def self.sort(lambda)
      return unless lambda.is_a?(Prism::LambdaNode) && !lambda.parameters
      order = PortableNamedScopes.single(lambda.body)
      return unless PortableNamedScopes.implicit_call?(order, :order)
      entries = PortableNamedScopes.keywords(order)
      return unless entries && entries.values.all? { _1.is_a?(Prism::SymbolNode) && %w[asc desc].include?(_1.unescaped) }
      entries.transform_values(&:unescaped)
    end

    # The options of a has_one call that the reader stands for: none, or a
    # literal class name, and an order scope.
    def self.contract(call)
      return if call.nil? || call.block
      arguments = call.arguments.arguments.drop(1)
      scope = arguments.shift if arguments.first.is_a?(Prism::LambdaNode)
      order = sort(scope) if scope
      return if (scope && !order) || arguments.size > 1
      options = arguments.first
      if options
        return unless options.is_a?(Prism::KeywordHashNode) && options.elements.one?
        entry = options.elements.first
        return unless entry.is_a?(Prism::AssocNode) && entry.key.slice == "class_name:" && entry.value.is_a?(Prism::StringNode)
        class_name = entry.value.unescaped
        return unless class_name.match?(/\A[A-Z][a-zA-Z0-9]*\z/)
      end
      { class_name:, order: }
    end

    # A target that the owner's namespace or class body may name another
    # way resolves to another constant.
    def self.ambiguous_target?(model_files, klass, owner, target)
      return true if model_files.values.any? { _1.match?(/\b#{owner}::#{target}\b/) }
      (klass.body&.body || []).any? do |node|
        case node
        when Prism::ModuleNode, Prism::ClassNode then node.constant_path.slice == target
        when Prism::ConstantWriteNode then node.name.to_s == target
        end
      end
    end

    # The reader is the target or nil: a caller that reads it as the
    # target without a check is refused.
    def self.examples(probe, report)
      row = report.fetch("rows").first or return
      owner, target, reader = "::#{row.fetch('owner')}", "::#{row.fetch('target')}", row.fetch("name")
      probe.accepts "record.#{reader}", record: owner, as: "#{target}?"
      probe.accepts "(value = record.#{reader}) ? value.id : nil", record: owner, as: "top"
      probe.refuses "record.#{reader}", record: owner, as: target
    end

    # Each reader is written as the target or nil, and Lean holds that the
    # first row a has_one finds is the owner's and of the target.
    def self.certify(lean, report, signatures)
      report.fetch("rows").each do |row|
        owner, name, target = "::#{row.fetch('owner')}", row.fetch("name"), row.fetch("target")
        raise "Changed singular association result" unless signatures.overloads(owner, name, kind: :instance) == ["() -> ::#{target}?"]
        lean.state "∀ (key : String) (ordered : List AssociationRow) (row : AssociationRow), " \
          "(∀ candidate ∈ ordered, candidate.model = #{lean.string(target)}) → firstRelated key ordered = some row → " \
          "row.owner = key ∧ row.model = #{lean.string(target)}",
          by: "fun key ordered row typed found => first_related_preserves_owner_and_model key _ ordered typed row found",
          about: "#{owner}##{name} reads a row of its own key and of #{target}"
      end
    end
  end
end

# frozen_string_literal: true

require "digest"
require_relative "../../../contract"
require_relative "../../../../application/portable_models"
require_relative "../../../../queries/portable_model_queries"

# The contract of a has_many through: a model that says
# `has_many :items, through: :orders`, where both links are direct
# has_many collections that the model queries can read, reads the items
# of its orders through an interface of its own whose rows are the
# items. README.md beside this file says what it stands on.
#
# It runs before the schema render: it gives the scan's reader its type
# with the words of the scanned model, and declares the interface with
# the target's readers. What the relations of such a collection give is
# the contract through_collections, at a place after the model queries
# wrote their interfaces.
#
# Boundary: this file reads the models' class bodies and the scan's
# associations. It loads no gem; through_associations_conformance.rb runs
# the association on the bundle's own Active Record.

module Contracts
  class ThroughAssociations < Contract
    about "A has_many through two direct has_many collections reads the target's rows that the owner's bridge rows hold, refuses create!, and deletes what a query of it selects."
    after "singular_associations"

    stands_on "activerecord",
      "lib/active_record/reflection.rb" => ["active_record._reflect_on_association(options[:through])",
        "through_reflection.klass._reflect_on_association(source_reflection_name)",
        "names = [name.to_s.singularize, name].collect(&:to_sym).uniq"],
      "lib/active_record/associations/through_association.rb" => ["unless source_reflection.belongs_to?",
        "raise HasManyThroughCantAssociateThroughHasOneOrManyReflection.new(owner, reflection)"],
      "lib/active_record/associations/has_many_through_association.rb" => ["class HasManyThroughAssociation < HasManyAssociation # :nodoc:",
        "save_through_record(record)"]
    at_run_time "the through and source reflections of the association",
      guarded: "the contract reads both links in the model files, each a direct has_many with no other name for the source, so the reflections are the ones it read"
    # It reads, filters, writes, and deletes through an association on
    # tables of its own.
    observed_by "through_associations_conformance"
    assumes "Conventional inflection and foreign keys", "Direct, unambiguous source and intermediate associations",
      "Ordinary Active Record query and association dispatch"

    # What the conformance must have seen for the reader to stand.
    SEEN = %i[empty direct filtered owner_filter write_blocked deleted].to_h { [_1, true] }.freeze
    LEFT = "unsupported options"
    # What the model queries read of an association to say whether they
    # read it as a collection.
    EDGE = %i[kind name target line order extension block_extension class_name polymorphic].freeze

    def self.write(page)
      models = page.models.to_h { [_1.name, _1] }
      candidates = models.values.flat_map do |model|
        model.associations.select { _1.kind == :has_many && _1.left == LEFT }.map { [model, _1] }
      end
      return page.note(rows: []) if candidates.empty?
      found = candidates.filter_map { |model, reader| through(page, model, reader, models) }
      return page.note(rows: []) if found.empty?
      page.observed(**SEEN)
      rows = found.map do |row, reader|
        reader.gives(row.fetch(:interface), target: row.fetch(:target), through: row.fetch(:through))
        row
      end
      page.add(rows.map { signature(_1) }.join)
      page.note(rows:)
    end

    # A has_many of the model with no `through:`, which the model queries
    # read as a collection of its target.
    def self.direct(model, name, models)
      reader = model.association(name)
      return unless reader && reader.kind == :has_many && reader.type && !reader[:through] && !reader[:block_extension]
      call = reader.call
      target = models.fetch(reader[:target])
      fields = PortableModelQueries.attributes(target.row).keys
      edge = EDGE.to_h { [_1, reader[_1]] }
      reader if call && PortableModelQueries.association_contract(edge, call, fields)
    end

    # `has_many :name, through: :bridge`, where the bridge and the source
    # are direct collections, and the bridge has no other association
    # that Active Record could take for the source.
    def self.through(page, owner, reader, models)
      call = reader.call
      declaration = call && PortableModelQueries.association_declaration(call)
      through = declaration&.fetch(:options)&.match(/\Athrough: :([a-z_][a-z_0-9]*)\z/)&.captures&.first or return
      bridge_reader = direct(owner, through, models) or return
      bridge = models.fetch(bridge_reader[:target])
      name = reader.name
      source = direct(bridge, name, models) or return
      target = models.fetch(source[:target])
      return if bridge.associations.any? { _1.name == target.row.fetch(:stem) && _1.name != name }
      stem = name.split("_").map(&:capitalize).join
      path = owner.path
      [{ owner: owner.name, name:, path:, line: reader[:line],
         sha256: Digest::SHA256.hexdigest(page.files.fetch(path)),
         bridge: bridge.name, target: target.name, through:, interface: "::#{owner.name}::_#{stem}Through",
         bridge_foreign_key: bridge_reader[:foreign_key], source_foreign_key: source[:foreign_key] },
       reader]
    end

    def self.signature(row)
      "interface #{row.fetch(:interface)}\n#{PortableModels.collection_readers(row.fetch(:target))}end\n"
    end

    # The reader gives its interface, whose rows are the target's; Lean
    # holds that the rows it selects are the target's and hang from a
    # bridge row of the owner.
    def self.certify(lean, report, signatures)
      report.fetch("rows").each do |row|
        owner, name, collection, target = row.values_at("owner", "name", "interface", "target")
        raise "Changed through reader" unless signatures.overloads("::#{owner}", name, kind: :instance) == ["() -> #{collection}"]
        raise "Changed through collection element" unless
          signatures.overloads(collection, "find", kind: :instance) == ["() { (::#{target}) -> boolish } -> ::#{target}?"]
        lean.state "∀ (owner : Nat) (bridges : List BridgeRow) (sources : List ThroughRow) (row : ThroughRow), " \
          "(∀ source ∈ sources, source.model = #{lean.string(target)}) → row ∈ throughRows owner bridges sources → " \
          "row.model = #{lean.string(target)} ∧ ∃ bridge ∈ bridges, bridge.owner = owner ∧ bridge.id = row.bridgeId",
          by: "fun owner bridges sources row typed selected => through_row_preserves_links owner _ bridges sources row typed selected",
          about: "::#{owner}##{name} reads the #{target} rows of its own #{row.fetch('through')}"
      end
    end
  end
end

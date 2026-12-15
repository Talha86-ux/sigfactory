# frozen_string_literal: true

require "prism"
require_relative "../../../contract"
require_relative "../../../../application/portable_models"
require_relative "../../../../queries/portable_model_queries"

# The contract of a polymorphic belongs_to and its inverse: a model that
# says `belongs_to :subject, polymorphic: true` over an integer key and a
# string type column reads the subject as some record or nil, and a model
# that says `has_many :notes, as: :subject` reads the notes that carry
# its tag and its id. README.md beside this file says what it stands on.
#
# It runs before the schema render: it gives the scan's readers their
# types with the words of the scanned model, and declares the interface
# of each inverse collection.
#
# Boundary: this file reads the models' class bodies and the scan's
# columns and associations. It loads no gem;
# polymorphic_associations_conformance.rb runs the associations on the
# bundle's own Active Record.

module Contracts
  class PolymorphicAssociations < Contract
    about "A polymorphic belongs_to over an integer key and a string type column reads some record or nil, and its inverse has_many reads the records that carry the owner's tag and id, unless the owner's id is not an integer."
    # The typed ids give the owner's id its type, and the through
    # associations take their edges first.
    after "through_associations"

    stands_on "activerecord",
      "lib/active_record/associations/belongs_to_polymorphic_association.rb" => [
        "type = owner[reflection.foreign_type]", "type.presence && owner.class.polymorphic_class_for(type)",
        "target_type = record ? record.class.polymorphic_name : nil"
      ],
      "lib/active_record/associations/association_scope.rb" => ["polymorphic_type = transform_value(owner.class.polymorphic_name)"],
      "lib/active_record/inheritance.rb" => ["store_full_class_name ? base_class.name : base_class.name.demodulize",
        "def polymorphic_class_for(name)"]
    at_run_time "type", :argument
    # It stores and reads notes of several owners on tables of its own.
    observed_by "polymorphic_associations_conformance"
    assumes "Ordinary Active Record class resolution, keys and model construction",
      "Stored type and ID jointly identify an inverse association"

    # What the conformance must have seen for the readers to stand.
    SEEN = %i[same_numeric_key inverse_separates_tags target_without_inverse sti_stores_base_tag missing_target
      unknown_tag_raises typed_key_forward typed_key_inverse_misses typed_key_assignment_missing].to_h { [_1, true] }.freeze
    LEFT = "unverified polymorphic key conversion"

    def self.write(page)
      models = page.models
      belongs = models.flat_map { |model| model.associations.filter_map { belongs_to(model, _1) } }
      inverses = models.flat_map { |model| model.associations.filter_map { inverse(model, _1, models, belongs) } }
      return if belongs.empty? && inverses.empty?
      page.observed(**SEEN)
      rows = (belongs + inverses).map do |row, reader|
        if row[:owner_key_type]
          reader.stays_left(LEFT)
        elsif row[:polymorphic]
          reader.gives("::ActiveRecord::Base?", foreign_key: row.fetch(:foreign_key), foreign_type: row.fetch(:foreign_type), polymorphic: true)
        else
          reader.gives(row.fetch(:interface), target: row.fetch(:target), polymorphic_as: row.fetch(:polymorphic_as))
        end
        row
      end
      page.add(signatures(rows))
      page.note(rows:)
    end

    # `belongs_to :name, polymorphic: true` and nothing else.
    def self.polymorphic?(call)
      args = call.arguments&.arguments
      return false unless !call.block && args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
      options = args.last
      return false unless options.is_a?(Prism::KeywordHashNode) && options.elements.one?
      entry = options.elements.first
      entry.is_a?(Prism::AssocNode) && entry.key.slice == "polymorphic:" && entry.value.is_a?(Prism::TrueNode)
    end

    # The key and the type column of a polymorphic belongs_to.
    def self.keys(model, name)
      key, discriminator = "#{name}_id", "#{name}_type"
      return unless model.column(key)&.type == "::Integer?" && model.column(discriminator)&.type == "::String?"
      { foreign_key: key, foreign_type: discriminator }
    end

    def self.belongs_to(model, reader)
      return unless reader.kind == :belongs_to && reader.left == "unsupported options"
      call = reader.call
      return unless call && polymorphic?(call)
      found = keys(model, reader.name) or return
      [{ owner: model.name, name: reader.name, polymorphic: true, **found }, reader]
    end

    # A has_many `as:` the name of a polymorphic belongs_to of the one
    # model whose table it names. An owner whose id is not an integer
    # stays without a type: its key may not be the number stored.
    def self.inverse(model, reader, models, belongs)
      return unless reader.kind == :has_many && reader.left == "unsupported options"
      call = reader.call
      declaration = call && PortableModelQueries.association_declaration(call)
      alias_name = declaration&.fetch(:options)&.match(/\Aas: :([a-z_][a-z_0-9]*)\z/)&.captures&.first or return
      targets = models.select { _1.table == reader.name }
      return unless targets.one?
      target = targets.first.name
      counterpart = belongs.map(&:first).find { _1[:owner] == target && _1[:name] == alias_name }
      id = model.column("id")
      return unless counterpart && id&.type
      keys = counterpart.slice(:foreign_type, :foreign_key)
      return [{ owner: model.name, name: reader.name, owner_key_type: id.type, **keys }, reader] if id.type != "::Integer?"
      stem = reader.name.split("_").map(&:capitalize).join
      [{ owner: model.name, name: reader.name, interface: "::#{model.name}::_#{stem}Polymorphic", target:, polymorphic_as: alias_name, **keys }, reader]
    end

    def self.signatures(rows)
      rows.filter_map do |row|
        next unless row[:polymorphic_as]
        "interface #{row.fetch(:interface)}\n#{PortableModels.collection_readers(row.fetch(:target))}end\n"
      end.join
    end

    # A polymorphic reader is some record or nil, so a narrower type is
    # refused; an inverse yields its target.
    def self.examples(probe, report)
      rows = report.fetch("rows")
      row = rows.find { _1["polymorphic"] } or return
      inverse = rows.find { _1["polymorphic_as"] }
      owner = (inverse || rows.find { _1["owner_key_type"] })&.fetch("owner")
      note = "::#{row.fetch('owner')}"
      probe.accepts "note.#{row.fetch('name')}", note:, as: "::ActiveRecord::Base?"
      probe.refuses "note.#{row.fetch('name')}", note:, as: owner ? "::#{owner}?" : "::String?"
      return unless inverse
      probe.accepts "owner.#{inverse.fetch('name')}.map { |note| note }", owner: "::#{inverse.fetch('owner')}",
        as: "::Array[::#{inverse.fetch('target')}]"
    end

    # The reader of a polymorphic belongs_to is some record or nil. An
    # inverse is its interface, whose rows are the target's; Lean holds
    # that the rows it selects carry the owner's tag and key. An inverse
    # whose owner's key is not an integer has no reader, and Lean holds
    # that no row matches a key with no encoding.
    def self.certify(lean, report, signatures)
      report.fetch("rows").each do |row|
        owner, name = "::#{row.fetch('owner')}", row.fetch("name")
        if row["polymorphic"]
          raise "Changed open polymorphic result" unless signatures.overloads(owner, name, kind: :instance) == ["() -> ::ActiveRecord::Base?"]
        elsif row["owner_key_type"]
          raise "Unverified polymorphic reader" unless signatures.methods(owner, name, kind: :instance).empty?
          lean.state "∀ (rows : List PolymorphicRow), polymorphicRows #{lean.string(row.fetch('owner'))} none rows = []",
            by: "fun rows => missing_encoded_key_matches_no_row _ rows", about: "#{owner}##{name} has no reader: its key has no encoding"
        else
          interface, target = row.fetch("interface"), "::#{row.fetch('target')}"
          raise "Changed polymorphic collection" unless signatures.overloads(owner, name, kind: :instance) == ["() -> #{interface}"]
          raise "Changed polymorphic collection element" unless
            signatures.overloads(interface, "find", kind: :instance) == ["() { (#{target}) -> boolish } -> #{target}?"]
          lean.state "∀ (key : Nat) (rows : List PolymorphicRow) (row : PolymorphicRow), " \
            "row ∈ polymorphicRows #{lean.string(row.fetch('owner'))} (some key) rows → row.tag = #{lean.string(row.fetch('owner'))} ∧ row.key = key",
            by: "fun key rows row selected => polymorphic_row_preserves_tag_and_key _ key rows row selected",
            about: "#{owner}##{name} reads the rows of its own tag and key"
        end
      end
    end
  end
end

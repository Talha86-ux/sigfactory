# frozen_string_literal: true

require "digest"
require_relative "../../../contract"
require_relative "../../../../queries/portable_model_queries"

# The contract of an identifier class per table: a model that says
# `Id = Class.new(TypedId)` and `attribute :id, Id.type`, and a model
# whose foreign key says `attribute :owner_id, Owner::Id.type`, reads
# that column as the identifier of its own table, and the collection's
# id reader (`owner.item_ids`) gives a list of them. README.md beside
# this file says what it stands on.
#
# It runs before the schema render: it gives the id columns the
# identifier in place of the Integer the scan read, declares the codec
# and the identifier classes, and the collection id readers.
#
# Boundary: this file reads the models' class bodies and the scan's
# columns. It loads no gem and no file of the application; its
# conformance runs the application's codec, and the contract compares
# the codec it ran with the application's file.

module Contracts
  class TypedIds < Contract
    about "A column that a model reads with an identifier class of TypedId is that identifier, and a collection's id reader is a list of them."
    after "scanned"

    stands_on "activemodel",
      "lib/active_model/attribute_registration.rb" => [
        "ActiveModel::AttributeRegistration::ClassMethods#attribute: def attribute(name, type = nil, default: (no_default = true), **options)",
        "ActiveModel::AttributeRegistration::ClassMethods#attribute: type = resolve_type_name(type, **options) if type.is_a?(Symbol)"
      ]
    stands_on "activerecord",
      "lib/active_record/associations/collection_association.rb" => [
        "ActiveRecord::Associations::CollectionAssociation#ids_reader: def ids_reader",
        "ActiveRecord::Associations::CollectionAssociation#ids_reader: target.pluck(*reflection.association_primary_key)",
        "ActiveRecord::Associations::CollectionAssociation#ids_reader: @association_ids ||= scope.pluck(*reflection.association_primary_key)"
      ]
    at_run_time "attribute_types",
      assumed: "no attribute call after the class body, and no gem, gives the column another type than the class body's"
    observed_by "typed_ids_conformance"
    # The codec is the application's own class. The conformance runs the
    # application's codec, and the contract holds it to this file.
    CODEC = "app/models/typed_id.rb"
    asks(CODEC) { Digest::SHA256.hexdigest(_1) }
    assumes "the identifier codec source matches the checked implementation",
      "integer storage and conventional association primary keys", "constructed identifier values use integer payloads",
      "no later attribute or association override"

    # The scan leaves a column that the class body reads with `attribute`
    # ("explicit model definition"), so the contract gives one that has
    # no type yet.
    def self.write(page)
      models = page.models
      codec = page.asked[CODEC] or page.stop("no local identifier codec")
      page.stop("identifier codec source differs from the application's") unless Digest::SHA256.hexdigest(page.files.fetch(CODEC)) == codec
      definitions = PortableSchema.model_nodes(page.files.select { |path, _| path.start_with?("app/", "lib/") }).fetch("TypedId", [])
      page.stop("identifier codec has another class declaration") unless definitions.map(&:first) == [CODEC]
      rows = models.map(&:row)
      fields = bindings(page.files, rows)
      return if fields.empty?
      seen = page.observed
      page.stop("identifier codec source differs from the conformance") unless seen["codec"] == codec
      fields.each do |field|
        model = models.find { _1.name == field.fetch(:owner) }
        model.column(field.fetch(:field)).gives(field.fetch(:read), input_type: field.fetch(:input))
      end
      classes = fields.map { _1.fetch(:nominal) }.uniq
      readers = collection_readers(page.files, rows, fields)
      # Money reads the same declaration of `attribute`; the stage that
      # comes first writes it.
      page.add(ATTRIBUTE + signatures(classes, readers))
      page.note(fields:, classes:, readers:)
    end

    def self.certify(lean, report, signatures)
      report.fetch("classes").each do |name|
        raise "Changed identifier superclass of #{name}" unless signatures.superclass(name) == "TypedId" &&
          signatures.overloads(name, :[], kind: :singleton) == ["(::Integer) -> instance"]
      end
      report.fetch("fields").each do |row|
        owner, field, kind, read = row.values_at("owner", "field", "nominal", "read")
        raise "Changed identifier reader #{owner}##{field}" unless read == "::#{kind}?" && signatures.returns(owner, field) == read
      end
      report.fetch("readers").each do |row|
        raise "Changed association identifiers" unless signatures.returns(row.fetch("owner"), row.fetch("method")) == "::Array[::#{row.fetch('nominal')}?]"
      end
      seen = report.fetch("observations")
      identifiers, owners = seen.values_at("id", "foreign")
      raise "Ambiguous identifier observations" unless identifiers.one? && owners.one?
      id = identifiers.first
      foreign = owners.first
      raise "Mismatched identifier observation" unless seen.fetch("unsaved") == [id, nil] &&
        seen.fetch("selected") == [id] && seen.fetch("found") == [foreign] &&
        seen.fetch("rejected") == [true, true] && seen.fetch("invalid_nil")
      a, b = lean.word(id.fetch("class")), lean.word(foreign.fetch("class"))
      i, j = id.fetch("value"), foreign.fetch("value")
      raise "Missing integer payload" unless i.is_a?(Integer) && j.is_a?(Integer)
      lean.state "serialize #{b} (.tagged ⟨#{a}, #{i}⟩) = .error ()", by: "wrong_domain_rejected _ _ _ (by decide)",
        about: "An identifier of another table is refused."
      lean.state "serialize #{b} (.tagged ⟨#{b}, #{j}⟩) = .ok (some #{j})", by: "(matching_domain_roundtrip _ _).1",
        about: "An identifier of its own table is written as its number."
      lean.state "([some #{i}, none] : List (Option Int)).map (deserialize #{a}) = [some ⟨#{a}, #{i}⟩, none]", by: Lean::DECIDED,
        about: "A loaded list of ids keeps the nil of a record that is not saved."
    end

    # The declaration of `attribute` on a model's class. The money
    # contract reads it too, and writes it only when this one did not.
    ATTRIBUTE = <<~RBS
      module ::ActiveModel
        module Type
          class Value
          end
        end
      end
      class ::ActiveRecord::Base
        def self.attribute: (::Symbol, ?(::Symbol | ::ActiveModel::Type::Value)?) -> void
      end
    RBS

    class << self
      def subclass?(node)
        return false unless node.is_a?(Prism::ConstantWriteNode) && node.name == :Id
        value = node.value
        value.is_a?(Prism::CallNode) && value.name == :new && value.receiver&.slice == "Class" && !value.block &&
          value.arguments&.arguments&.map(&:slice) == ["TypedId"]
      end

      def attribute(node, owner, owners)
        return unless node.is_a?(Prism::CallNode) && node.name == :attribute && !node.receiver && !node.block
        args = node.arguments&.arguments
        return unless args&.size == 2 && args.first.is_a?(Prism::SymbolNode)
        type = args.last
        return unless type.is_a?(Prism::CallNode) && type.name == :type && !type.arguments && !type.block && !type.safe_navigation?
        receiver = type.receiver&.slice
        nominal = receiver == "Id" ? "#{owner}::Id" : receiver
        return unless owners.include?(nominal)
        [args.first.unescaped, nominal]
      end

      # The columns that a model reads with an identifier class: its own
      # id, and a foreign key read with another model's.
      def bindings(files, models)
        groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
        classes = models.to_h { [_1.fetch(:owner), groups.fetch(_1.fetch(:owner)).first.last] }
        owners = classes.filter_map do |owner, klass|
          writes = (klass.body&.body || []).grep(Prism::ConstantWriteNode).select { _1.name == :Id }
          "#{owner}::Id" if writes.one? && subclass?(writes.first)
        end
        models.flat_map do |model|
          owner = model.fetch(:owner)
          statements = classes.fetch(owner).body&.body || []
          attrs = statements.filter_map { attribute(_1, owner, owners) }
          attrs.filter_map do |field, nominal|
            matching = statements.grep(Prism::CallNode).select do |call|
              %i[attribute enum serialize normalizes encrypts store attr_reader attr_accessor alias_attribute].include?(call.name) &&
                (call.arguments&.arguments || []).any? { PortableSchema.literal(_1) == field }
            end
            column = model.fetch(:columns).find { _1[:name] == field }
            overridden = statements.grep(Prism::DefNode).any? { %W[#{field} #{field}=].include?(_1.name.to_s) }
            next unless matching.one? && !overridden && column && %i[integer bigint].include?(column[:kind])
            { owner:, field:, nominal:, path: model.fetch(:path), line: matching.first.location.start_line,
              read: "::#{nominal}?", input: "(::#{nominal} | ::Integer | ::String)?" }
          end
        end
      end

      # The id readers of a has_many whose target's id is an identifier.
      def collection_readers(files, models, fields)
        tables = models.to_h { [_1.fetch(:table), _1] }
        groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") }, true)
        models.flat_map do |model|
          name = model.fetch(:owner)
          node = groups.fetch(name).first.last
          statements = node.body&.body || []
          statements.grep(Prism::CallNode).filter_map do |call|
            next unless call.name == :has_many && !call.receiver && !call.block
            args = call.arguments&.arguments || []
            target = tables[PortableSchema.literal(args.first)]
            next unless target && args.first.is_a?(Prism::SymbolNode)
            next unless args.drop(1).all? do |arg|
              PortableModelQueries.order_columns(arg) ||
                (arg.is_a?(Prism::KeywordHashNode) && arg.elements.all? do |entry|
                  entry.is_a?(Prism::AssocNode) &&
                    ((entry.key.slice == "dependent:" && entry.value.slice == ":destroy") ||
                     (entry.key.slice == "extend:" && entry.value.is_a?(Prism::ConstantReadNode)))
                end)
            end
            next unless target.fetch(:columns).any? { _1[:name] == "#{model.fetch(:stem)}_id" }
            id = fields.find { _1[:owner] == target[:owner] && _1[:field] == "id" }
            next unless id
            method = "#{target.fetch(:stem)}_ids"
            next if statements.grep(Prism::DefNode).any? { _1.name.to_s == method }
            { owner: name, method:, nominal: id.fetch(:nominal), path: model.fetch(:path), line: call.location.start_line,
              type: "::Array[#{id.fetch(:read)}]" }
          end
        end
      end

      def signatures(classes, readers)
        rbs = +<<~RBS
          class ::TypedId[Value]
            def self.[]: [A] (A) -> ::TypedId[A]
            def initialize: (Value) -> void
            def value: () -> Value
            def self.type: () -> ::TypedId::Type
            class Type < ::ActiveModel::Type::Value
              def initialize: (singleton(::TypedId)) -> void
              def id_class: () -> singleton(::TypedId)
              def type: () -> :integer
              def cast: (::TypedId[::Integer] | ::Integer | ::String | nil) -> ::TypedId[::Integer]?
              def serialize: (::TypedId[::Integer] | ::Integer | ::String | nil) -> ::Integer?
              def deserialize: (::Integer | ::String | nil) -> ::TypedId[::Integer]?
            end
          end
        RBS
        classes.each { rbs << "class ::#{_1} < ::TypedId[::Integer]\n  def self.[]: (::Integer) -> instance\nend\n" }
        readers.group_by { _1.fetch(:owner) }.each do |name, rows|
          rbs << "class ::#{name}\n"
          rows.each { rbs << "  def #{_1.fetch(:method)}: () -> #{_1.fetch(:type)}\n" }
          rbs << "end\n"
        end
        rbs
      end
    end
  end
end

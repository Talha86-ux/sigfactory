# frozen_string_literal: true

# The contract of a belongs_to reader whose key is NOT NULL and has a
# foreign key to the target's table: it is nil only until its record is
# saved. README.md beside this file says what it stands on.
#
# It writes no signature. The reader keeps its nil in the signatures,
# because a record from `new` gives nil. The contract says what a saved
# record gives (`page.when_saved`), and the pipeline writes the saved
# world from that.
#
# Boundary: this file reads the schema facts of each model, its
# belongs_to edges, and what a booted copy of the application said about
# default scopes. It loads no gem; saved_belongs_to_readers_conformance.rb
# reads the readers on the bundle's own Active Record.

require_relative "../../../contract"

module Contracts
  class SavedBelongsToReaders < Contract
    about "The reader of a belongs_to whose key column is NOT NULL and has a foreign key to the target's table gives the target on a saved record: it is nil only until the record is saved."
    # It reads the facts of the models, which stand before the first
    # place, and no signature. The last place holds every reader.
    after "with_application"

    stands_on "activerecord",
      "lib/active_record/associations/singular_association.rb" => [
        "ActiveRecord::Associations::SingularAssociation#reader: reload",
        "ActiveRecord::Associations::SingularAssociation#find_target: super.then(&:first)"
      ],
      "lib/active_record/associations/association.rb" => [
        "ActiveRecord::Associations::Association#reload: load_target",
        "ActiveRecord::Associations::Association#load_target: @target = find_target(async: false) if (@stale_state && stale_target?) || find_target?",
        "ActiveRecord::Associations::Association#scope: target_scope.merge!(association_scope)",
        "ActiveRecord::Associations::Association#target_scope: AssociationRelation.create(klass, self).merge!(klass.scope_for_association)"
      ],
      "lib/active_record/associations/belongs_to_association.rb" => [
        "ActiveRecord::Associations::BelongsToAssociation#find_target?: !loaded? && foreign_key_present? && klass",
        "ActiveRecord::Associations::BelongsToAssociation#foreign_key_present?: Array(reflection.foreign_key).all? { |fk| owner._read_attribute(fk) }"
      ]
    at_run_time "reflection.foreign_key", assumed: "the key is the column the belongs_to names by convention, as the stage that typed the reader read it"
    at_run_time "klass.scope_for_association", assumed: "the target has no default scope, as the booted copy of the application said, and no `scoping` block on the target is open around the read"
    at_run_time "owner._read_attribute", assumed: "the key holds the value that the database stored for the saved record"
    # It saves and loads records on tables of its own, with the foreign
    # key on, and hands over the guards under which the reader gave the
    # target.
    observed_by "saved_belongs_to_readers_conformance"
    assumes "No row of the target is deleted between the load of the record and the read",
      "The code does not assign nil to the reader or to the key of a saved record",
      "The reader runs on a record that the database holds: a callback before the first save, and code on a record from `new`, can see the nil",
      "The foreign key is checked by the database for every row: it was added with validation and is not deferred"

    # What the conformance saw, which the contract is written for.
    GUARDS = %w[not_null foreign_key].freeze

    def self.write(page)
      models = page.report.fetch(:models)
      readers = models.flat_map { |model| saved_readers(model, models).map { [model, _1] } }
      return if readers.empty?
      page.observed(guards: GUARDS)
      rows = readers.map do |model, edge|
        target = edge.fetch(:target)
        table = models.find { _1[:owner] == target }.fetch(:table)
        page.when_saved(model.fetch(:owner), edge.fetch(:name), written: "::#{target}?", gives: "::#{target}",
          because: "#{model.fetch(:table)}.#{edge.fetch(:foreign_key)} is NOT NULL and has a foreign key to #{table}")
        { model: model.fetch(:owner), reader: edge.fetch(:name), target: }
      end
      page.note(readers: rows)
    end

    # Lean decides the guards the conformance saw the target under and
    # the readers the run wrote for a saved record: each one the type it
    # is written with, less its nil.
    def self.certify(lean, report, _signatures)
      guards = report.fetch("observations").fetch("guards").map { lean.string(_1) }
      saved = report.fetch("saved", []).map { lean.tuple(lean.string(_1.fetch("written")), lean.string(_1.fetch("gives"))) }
      lean.decide "agrees", lean.list(guards), lean.list(saved),
        about: "the guards under which the reader gave the target, and each saved reader as its written type less nil"
    end

    class << self
      # The belongs_to edges of one model that the contract speaks of:
      # typed by the stages before as the target or nil, with no scope,
      # on a NOT NULL key that the schema's foreign key points at the
      # target's table, and a target that the booted copy saw with no
      # default scope.
      def saved_readers(model, models)
        model.fetch(:associations).select do |edge|
          next false unless edge[:kind].to_s == "belongs_to" && edge[:target] && !edge[:scoped]
          next false unless edge[:type] == "::#{edge[:target]}?" && edge[:key_table] == model[:table]
          target = models.find { _1[:owner] == edge[:target] }
          key = model.fetch(:columns).find { _1[:name] == edge[:foreign_key] }
          target && target[:default_scoped] == false && key && key[:required] && key[:references] == target[:table]
        end
      end
    end
  end
end

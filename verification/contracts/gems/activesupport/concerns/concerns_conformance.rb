# frozen_string_literal: true

# Installs a concern of its own in two hosts and a single-table subclass,
# on tables in memory: the included block's scope orders each host's own
# records, the class method and the instance method are the concern's,
# the class method gives what the translation gives (an Array where the
# translation is one) and the instance method a String, and a model that
# does not include the concern has neither. Where the single-table lines
# stand, it reads the scope through a subclass: the subclass's records and
# its descendants', no parent's or sibling's, each loaded as its class. It
# hands the contract what it saw, with the class methods of a model, which
# no scope may take as a name.

require_relative "../../../conformance"

Contracts::Conformance.run("concerns", database: :memory, plan: :required) do |check|
  check.table(:concern_crates) { |t| t.string :type }
  check.table(:concern_keepers)
  check.table(:concern_parcels)

  module ConcernsConformance
    module Stamped
      extend ActiveSupport::Concern

      included do
        scope :by_latest, -> { order(id: :desc) }
      end

      class_methods do
        def prefix = model_name.human
      end

      def tag = "#{self.class.prefix} #{id}"
    end

    class Crate < ActiveRecord::Base
      include Stamped
      self.table_name = "concern_crates"
    end

    class Keeper < ActiveRecord::Base
      include Stamped
      self.table_name = "concern_keepers"
    end

    class Parcel < ActiveRecord::Base
      self.table_name = "concern_parcels"
    end

    class SpecialCrate < Crate
    end

    class SpecializedCrate < SpecialCrate
    end

    class ReserveCrate < Crate
    end
  end

  crate = ConcernsConformance::Crate.create!
  keeper = ConcernsConformance::Keeper.create!
  seen = check.observing do
    hosts = [ConcernsConformance::Crate, ConcernsConformance::Keeper, ConcernsConformance::SpecialCrate]
    ordinary = I18n.backend
    backend = I18n::Backend::Simple.new
    backend.store_translations(:en, activerecord: { models: { "concerns_conformance/crate" => ["crate", "box"] } })
    translated = I18n.with_locale(:en) do
      I18n.backend = backend
      [crate.class.prefix, crate.tag]
    ensure
      I18n.backend = ordinary
    end
    check.holds("the instance method interpolates the class method and the reader") do
      translated.last == "#{translated.first} #{crate.id}" && keeper.tag.end_with?(" #{keeper.id}")
    end
    {
      class_methods: hosts.all? { _1.method(:prefix).owner == ConcernsConformance::Stamped::ClassMethods },
      instance_methods: hosts.all? { _1.instance_method(:tag).owner == ConcernsConformance::Stamped },
      scopes: hosts.all? { _1.by_latest.model == _1 && _1.by_latest.ids == _1.ids.sort.reverse },
      unrelated: ConcernsConformance::Parcel.respond_to?(:by_latest) || ConcernsConformance::Parcel.new.respond_to?(:tag),
      translation: translated.first.class.name,
      interpolation: translated.last.class.name
    }
  end
  check.saw(**seen, reserved_scope_names: ActiveRecord::Base.methods.map(&:to_s).uniq.sort)

  if check.part?(:single_table)
    inherited = check.observing do
      child = ConcernsConformance::SpecialCrate.create!
      descendant = ConcernsConformance::SpecializedCrate.create!
      sibling = ConcernsConformance::ReserveCrate.create!
      scoped = ConcernsConformance::SpecialCrate.by_latest
      chained = scoped.where.not(id: descendant.id).order(:id).limit(1)
      decoder_rejects_sibling = begin
        ConcernsConformance::SpecialCrate.instantiate(sibling.attributes)
        false
      rescue ActiveRecord::SubclassNotFound
        true
      end
      {
        filtered: scoped.ids.sort == [child.id, descendant.id].sort,
        parent_excluded: !scoped.where(id: crate.id).exists?,
        sibling_excluded: !scoped.where(id: sibling.id).exists?,
        descendant_loaded: scoped.where(id: descendant.id).first!.instance_of?(ConcernsConformance::SpecializedCrate),
        direct_loaded: scoped.where(id: child.id).first!.instance_of?(ConcernsConformance::SpecialCrate),
        decoder_rejects_sibling:,
        chained: chained.model == ConcernsConformance::SpecialCrate && chained.first! == child
      }
    end
    check.saw(inherited_scope: inherited)
  end
end

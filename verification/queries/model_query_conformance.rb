# frozen_string_literal: true

require "digest"
require "json"
require "set"
require_relative "../../test/fixture/shop/config/environment"

module ModelQueryConformance
  def self.string_builder
    letters = ("a".."z").to_a
    random = Random.new(17)
    results = (1..12).map do
      (1..3).map { (1..3).map { letters.sample(random:) }.join }.join("-")
    end
    empty = ("z".."a").to_a
    evidence = { letters: letters.size == 26 && letters.all? { _1.instance_of?(String) },
      sample: results.all? { _1.delete("-").chars.all? { |letter| letters.include?(letter) } },
      joined: results.all? { _1.instance_of?(String) && _1.match?(/\A[a-z]{3}(?:-[a-z]{3}){2}\z/) },
      empty_sample: empty.sample.nil?, empty_join: empty.join == "" }
    raise "Unexpected string-building behavior" unless evidence.values.all?
    evidence
  end

  def self.validation
    sample = const_set(:ConformanceValidation, Class.new(ActiveRecord::Base))
    sample.table_name = "conformance_validations"
    sample.validates(:label, presence: true, length: { maximum: 4 })
    sample.validates(:code, presence: true, uniqueness: true, format: { with: /\A[a-z]+\z/ })
    sample.create!(label: "good", code: "used")
    probes = { presence: [nil, "free", :label, :blank], length: ["large", "free", :label, :too_long],
      format: ["good", "1", :code, :invalid], uniqueness: ["good", "used", :code, :taken] }
    evidence = probes.transform_values do |label, code, field, reason|
      record = sample.new(label:, code:)
      !record.valid? && record.errors.of_kind?(field, reason)
    end
    evidence[:valid] = sample.new(label: "good", code: "free").valid?
    raise "Unexpected built-in validation behavior" unless evidence.values.all?
    evidence
  end

  def self.construction(shelf, keeper)
    yielded = nil
    record = Parcel.new(shelf:, keeper:, label: "built") { yielded = _1 }
    special = Shelf.new(type: SpecialShelf.sti_name)
    unknown = begin
      Parcel.new(missing: 1)
      false
    rescue ActiveModel::UnknownAttributeError
      true
    end
    raw = ActionController::Parameters.new(label: "raw")
    unpermitted = begin
      Parcel.new(raw)
      false
    rescue ActiveModel::ForbiddenAttributesError
      true
    end
    permitted = Parcel.new(raw.permit(:label))
    # Each key of the hash goes through its writer, and the writer gives
    # back what it was handed.
    written = Parcel.new
    returned = (written.label = "built")
    evidence = { record: record.instance_of?(Parcel) && record.new_record? && record.label == "built",
      block: yielded.equal?(record), subclass: special.instance_of?(SpecialShelf) && special.is_a?(Shelf),
      unknown_rejected: unknown, unpermitted_rejected: unpermitted,
      permitted: permitted.instance_of?(Parcel) && permitted.label == "raw",
      writer: returned == "built" && written.attributes == Parcel.new(label: "built").attributes }
    raise "Unexpected model construction #{evidence}" unless evidence.values.all?
    evidence
  end

  def self.datetime
    plain = const_set(:ConformancePlainDate, Class.new(ActiveRecord::Base))
    zoned = const_set(:ConformanceZonedDate, Class.new(ActiveRecord::Base))
    plain.table_name = zoned.table_name = "conformance_datetime_records"
    plain.time_zone_aware_attributes = false
    zoned.time_zone_aware_attributes = true
    zoned.time_zone_aware_types = [:datetime]
    stamp = Time.utc(2022, 7, 8, 9, 10, 11)
    Time.use_zone("Tokyo") do
      saved = plain.create!(observed_at: stamp, required_at: stamp)
      absent = plain.create!(required_at: stamp)
      without_zone = plain.find(saved.id).observed_at
      with_zone = zoned.find(saved.id).observed_at
      evidence = { plain: without_zone.instance_of?(Time), zoned: with_zone.instance_of?(ActiveSupport::TimeWithZone),
        stored_nil: plain.find(absent.id).observed_at.nil? && zoned.find(absent.id).observed_at.nil?,
        unset_required: plain.new.required_at.nil? && zoned.new.required_at.nil?,
        same_epoch: without_zone.to_i == stamp.to_i && with_zone.to_i == stamp.to_i }
      raise "Unexpected datetime values" unless evidence.values.all?
      evidence
    end
  end

  def self.iterates_records?(relation)
    records = relation.records
    yielded = []
    result = relation.each { |record| yielded << record; :ignored }
    enumerator = relation.each
    result.equal?(records) && yielded == records && yielded.all? { _1.is_a?(relation.model) } &&
      enumerator.is_a?(Enumerator) && enumerator.to_a == records && enumerator.each { :ignored }.equal?(records)
  end

  def self.iteration(relation, collection)
    empty = relation.where(label: "missing")
    rejected = begin
      relation.each(:extra)
      false
    rescue ArgumentError
      true
    end
    evidence = { relation: relation.records.any? && iterates_records?(relation),
      collection: collection.records.any? && iterates_records?(collection),
      empty: empty.records.empty? && iterates_records?(empty), extra_argument_rejected: rejected }
    raise "Unexpected Active Record iteration" unless evidence.values.all?
    evidence
  end

  def self.ordered_finders(records, collection)
    model = records.first.class
    ids = records.map(&:id).sort
    asc = model.order(:id, :label).where(id: ids)
    desc = model.order(id: :desc).where(id: ids)
    before = model.where(id: ids)
    ordered = before.order(:id)
    missing = model.order(:id).where(id: [])
    proxy = collection.order(:id).where(id: ids)
    associated_ids = records.sort_by { [_1.label, _1.id] }.map(&:id)
    active_record = Gem.loaded_specs.fetch("activerecord").full_gem_path
    active = [[model.method(:order), "lib/active_record/querying.rb"],
      [asc.method(:order), "lib/active_record/relation/query_methods.rb"],
      [asc.method(:last), "lib/active_record/relation/finder_methods.rb"],
      [collection.method(:last), "lib/active_record/associations/collection_proxy.rb"]]
    raise "Unexpected ordered finder dispatch" unless active.all? do |method, path|
      method.source_location&.first == File.join(active_record, path)
    end
    invalid_direction = begin
      model.order(id: :down)
      false
    rescue ArgumentError
      true
    end
    evidence = {
      model_identity: [asc, desc, ordered, proxy].all? { _1.is_a?(ActiveRecord::Relation) && _1.model == model },
      fresh_relation: !before.equal?(ordered) && before.order_values.empty? && ordered.order_values.any?,
      sorted_symbols: asc.last.id == ids.last && asc.last.instance_of?(model),
      sorted_directions: desc.last.id == ids.first,
      counted: asc.last(2).map(&:id) == ids.last(2) && desc.last(2).map(&:id) == ids.reverse.last(2),
      loaded: asc.load.last.id == ids.last && asc.last(2).map(&:id) == ids.last(2),
      limited: desc.limit(2).last.id == ids.reverse.first(2).last,
      empty: missing.last.nil? && missing.last(2).empty?,
      zero: desc.last(0).empty?,
      nil_argument: desc.last(nil).id == ids.first,
      collection: proxy.last(2).map(&:id) == associated_ids.last(2) && collection.last.instance_of?(model),
      invalid_direction:,
      raw_sql: raw_sql(model, collection, ids)
    }
    raise "Unexpected ordered finder behavior #{evidence}" unless evidence.values.all?
    evidence
  end

  # Arel.sql with no binds gives a SqlLiteral, which is a String, and hands
  # one back as it is; with binds it gives a bound literal. order takes the
  # literal as written SQL on a model and on an association.
  def self.raw_sql(model, collection, ids)
    literal = Arel.sql("id DESC")
    retried = Arel.sql("id DESC", retryable: true)
    bound = Arel.sql("id = ?", 1)
    ordered = model.order(Arel.sql("id DESC")).where(id: ids)
    proxied = collection.order(Arel.sql("id DESC"))
    # A plain string naming a column, with a direction in either case,
    # passes; any other text raises before a query runs.
    plain = model.order("id DESC").where(id: ids)
    lower = model.order("id desc", "id").where(id: ids)
    refused = begin
      model.order("id; DROP TABLE x").to_a
      false
    rescue ActiveRecord::UnknownAttributeReference
      true
    end
    literal.instance_of?(Arel::Nodes::SqlLiteral) && literal.is_a?(String) && literal == "id DESC" &&
      retried.instance_of?(Arel::Nodes::SqlLiteral) && Arel.sql(literal).equal?(literal) &&
      !bound.is_a?(Arel::Nodes::SqlLiteral) &&
      ordered.is_a?(ActiveRecord::Relation) && ordered.model == model && ordered.last.id == ids.first &&
      proxied.is_a?(ActiveRecord::Relation) && proxied.model == model &&
      plain.is_a?(ActiveRecord::Relation) && plain.model == model && plain.last.id == ids.first && lower.last.id == ids.first && refused
  end

  def self.primary_abstract_class
    old = ActiveRecord.application_record_class
    source = ActiveRecord::Base.method(:primary_abstract_class).source_location&.first
    expected = File.join(Gem.loaded_specs.fetch("activerecord").full_gem_path, "lib/active_record/inheritance.rb")
    raise "Unexpected primary abstract class implementation" unless source == expected
    first = const_set(:PrimaryAbstractRecord, Class.new(ActiveRecord::Base))
    other = const_set(:CompetingAbstractRecord, Class.new(ActiveRecord::Base))
    ActiveRecord.application_record_class = nil
    result = first.primary_abstract_class
    evidence = { same_class: result.equal?(first), abstract: first.abstract_class?,
      registered: ActiveRecord.application_record_class.equal?(first), repeat: first.primary_abstract_class.equal?(first) }
    evidence[:conflict_preserved] = begin
      other.primary_abstract_class
      false
    rescue ArgumentError
      ActiveRecord.application_record_class.equal?(first) && !other.abstract_class?
    end
    raise "Unexpected primary abstract class result" unless evidence.values.all?
    evidence
  ensure
    ActiveRecord.application_record_class = old
  end

  class DelegationTarget
    def name = "forwarded"
    def local = "target"
    def render(value, prefix:) = "#{prefix}#{value}"

    private

    def secret = "private"
  end

  class StrictForwarder
    def initialize(record)
      @record = record
    end

    attr_reader :record
    delegate_missing_to :record

    def local = "owner"
  end

  class OptionalForwarder < StrictForwarder
    delegate_missing_to :record, allow_nil: true
  end

  def self.missing_delegation
    strict = StrictForwarder.new(DelegationTarget.new)
    optional = OptionalForwarder.new(nil)
    absent_raises = begin
      StrictForwarder.new(nil).name
      false
    rescue ActiveSupport::DelegationError
      true
    end
    private_raises = begin
      strict.secret
      false
    rescue NoMethodError => error
      error.name == :secret
    end
    actual = { public_reader: strict.respond_to?(:name) && strict.name == "forwarded",
      keyword_forwarding: strict.render("end", prefix: "start") == "startend",
      local_precedence: strict.local == "owner", absent_raises:, optional_returns_nil: optional.name.nil?,
      private_raises: private_raises && !strict.respond_to?(:secret, true),
      serialization_excluded: !strict.respond_to?(:marshal_dump) && !strict.respond_to?(:_dump) }
    raise "Unexpected missing method delegation results" unless actual.values.all?
    reserved = [ActiveRecord::Base, ApplicationRecord, NilClass].flat_map do |klass|
      klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
    end.map(&:to_s).uniq.sort
    actual.merge(reserved:)
  end

  module Taggable
    extend ActiveSupport::Concern

    included do
      scope :by_latest, -> { order(id: :desc) }
    end

    class_methods do
      def prefix = model_name.human
    end

    def tag = "#{self.class.prefix} #{id}"
  end

  module ShelfListing
    def heading = "Shelf parcels"
  end

  class Shelf < ActiveRecord::Base
    include Taggable
    self.table_name = "conformance_shelves"
    has_many :parcels, -> { order(:label, :id) }, class_name: "ModelQueryConformance::Parcel", dependent: :destroy, extend: ShelfListing
    has_many :tags, through: :parcels
    has_many :notes, as: :subject, class_name: "ModelQueryConformance::Note"
    accepts_nested_attributes_for :parcels
    has_many :priced_parcels, class_name: "ModelQueryConformance::Parcel", foreign_key: :shelf_id do
      def packed_total = where(phase: "packed").sum(:amount)
    end

    def self.create_factory_sample
      shelf = Shelf.create!
      shelf.parcels.create!(keeper_id: 1, label: "factory")
      shelf
    end

    def self.create_invalid_factory_sample
      shelf = Shelf.create!
      shelf.parcels.create!(keeper_id: 1, label: nil)
      shelf
    end
  end

  def self.factory
    record = Shelf.create_factory_sample
    child = record.parcels.first!
    rejected = begin
      Shelf.create_invalid_factory_sample
      false
    rescue ActiveRecord::NotNullViolation
      true
    end
    evidence = { record_kept: record.instance_of?(Shelf), association_created: child.instance_of?(Parcel) && child.shelf_id == record.id,
      failure_raises: rejected }
    raise "Unexpected model factory behavior" unless evidence.values.all?
    evidence
  end

  def self.nested_attributes(keeper)
    parent = Shelf.new
    parent.parcels_attributes = [{ keeper_id: keeper.id, label: "unsaved" }]
    child = parent.parcels.first
    built_only = child.instance_of?(Parcel) && child.new_record? && !Parcel.exists?(label: "unsaved")
    parent.save!
    saved_together = parent.persisted? && child.persisted? && child.shelf_id == parent.id
    parent.parcels_attributes = [{ id: child.id.to_s, label: "updated" }]
    update_staged = Parcel.find(child.id).label == "unsaved"
    parent.save!
    updated = child.reload.label == "updated"
    other = Shelf.create!(parcels_attributes: [{ keeper_id: keeper.id, label: "other" }])
    outside = other.parcels.first!
    unrelated_raises = begin
      parent.parcels_attributes = [{ id: outside.id, label: "wrong owner" }]
      false
    rescue ActiveRecord::RecordNotFound
      outside.reload.label == "other"
    end
    result = { built_only:, saved_together:, update_staged:, updated:, constructor: outside.shelf_id == other.id,
      unrelated_raises: }
    raise "Unexpected nested attribute results" unless result.values.all?
    result
  end

  class Keeper < ActiveRecord::Base
    include Taggable
    self.table_name = "conformance_keepers"
    has_one :latest_parcel, -> { order(seen_at: :desc) }, class_name: "ModelQueryConformance::Parcel"
  end

  def self.singular_association(shelf)
    keeper = Keeper.create!
    other = Keeper.create!
    empty = keeper.latest_parcel
    best = Parcel.create!(keeper:, shelf:, label: "best", seen_at: Time.utc(2025, 1, 2))
    older = Parcel.create!(keeper:, shelf:, label: "older", seen_at: Time.utc(2025, 1, 1))
    other_best = Parcel.create!(keeper: other, shelf:, label: "other", seen_at: Time.utc(2025, 1, 3))
    result = {
      absent: empty.nil?,
      selected: keeper.reload.latest_parcel == best,
      owner_filter: other.latest_parcel == other_best && keeper.latest_parcel.keeper_id == keeper.id,
      singular: keeper.latest_parcel.instance_of?(Parcel),
      not_last_inserted: keeper.latest_parcel.id < older.id
    }
    raise "Unexpected has_one reader results" unless result.values.all?
    result
  end

  class SpecialShelf < Shelf
  end

  class SpecializedShelf < SpecialShelf
  end

  class ReserveShelf < Shelf
  end

  def self.inherited_scope(shelf)
    child = SpecialShelf.create!
    descendant = SpecializedShelf.create!
    sibling = ReserveShelf.create!
    scoped = SpecialShelf.by_latest
    chained = scoped.where.not(id: descendant.id).order(:id).limit(1)
    decoder_rejects_sibling = begin
      SpecialShelf.instantiate(sibling.attributes)
      false
    rescue ActiveRecord::SubclassNotFound
      true
    end
    evidence = {
      filtered: scoped.ids.sort == [child.id, descendant.id].sort,
      parent_excluded: !scoped.where(id: shelf.id).exists?,
      sibling_excluded: !scoped.where(id: sibling.id).exists?,
      descendant_loaded: scoped.where(id: descendant.id).first!.instance_of?(SpecializedShelf),
      direct_loaded: scoped.where(id: child.id).first!.instance_of?(SpecialShelf),
      decoder_rejects_sibling:,
      chained: chained.model == SpecialShelf && chained.first! == child
    }
    raise "Unexpected inherited scope results" unless evidence.values.all?
    evidence
  end

  def self.concern(shelf, keeper)
    hosts = [Shelf, Keeper, SpecialShelf]
    ordinary = I18n.backend
    backend = I18n::Backend::Simple.new
    backend.store_translations(:en, activerecord: { models: { "model_query_conformance/shelf" => ["shelf", "rack"] } })
    translated = I18n.with_locale(:en) do
      I18n.backend = backend
      [shelf.class.prefix, shelf.tag]
    ensure
      I18n.backend = ordinary
    end
    result = {
      class_methods: hosts.all? { _1.method(:prefix).owner == Taggable::ClassMethods },
      instance_methods: hosts.all? { _1.instance_method(:tag).owner == Taggable },
      scopes: hosts.all? { _1.by_latest.model == _1 && _1.by_latest.ids == _1.ids.sort.reverse },
      unrelated: Parcel.respond_to?(:by_latest) || Parcel.new.respond_to?(:tag),
      translation: translated.first.class.name,
      interpolation: translated.last.class.name
    }
    raise "Unexpected Concern conformance" unless result == {
      class_methods: true, instance_methods: true, scopes: true, unrelated: false, translation: "Array", interpolation: "String"
    } && translated.last == "#{translated.first} #{shelf.id}" && keeper.tag.end_with?(" #{keeper.id}")
    result.merge(reserved_scope_names: ActiveRecord::Base.methods.map(&:to_s).uniq.sort)
  end

  class Parcel < ActiveRecord::Base
    self.table_name = "conformance_parcels"
    belongs_to :shelf, class_name: "ModelQueryConformance::Shelf"
    belongs_to :keeper, class_name: "ModelQueryConformance::Keeper"
    has_many :tags, class_name: "ModelQueryConformance::Tag", foreign_key: :parcel_id
    enum :phase, { ready: "r", packed: "p" }, default: "ready"
    enum :stage, %i[queued dispatched], default: :queued
    enum :delivery, { first_stop: 20, final_stop: 20, recalled: -4 }
    attribute :amount, Money::Type.new
    alias_attribute :remarks, :description
    scope :observed, -> { where.not(seen_at: nil) } do
      def newest_first = order(seen_at: :desc)
    end
    scope :fallback, -> { nil }
    def self.labelled = where.not(label: nil)
    before_create { raise ActiveRecord::Rollback if label == "rollback" }
    before_destroy { throw :abort if label == "blocked" }
  end

  def self.attribute_alias(shelf, keeper)
    fresh = Parcel.create!(shelf:, keeper:, label: "annotated", remarks: "initial")
    read = [fresh.description, fresh.remarks] == ["initial", "initial"]
    fresh.remarks = "changed"
    fresh.save!
    setter = fresh.reload.description == "changed" && fresh.remarks == "changed"
    scope = Parcel.where(remarks: "changed")
    sql_pluck = scope.pluck(:remarks) == ["changed"]
    loaded_pluck = scope.load.pluck(:remarks) == ["changed"]
    fresh.remarks = nil
    fresh.save!
    actual = { read:, setter: setter && fresh.reload.description.nil?,
      query: Parcel.where(id: fresh.id, remarks: nil).exists?,
      sql_pluck:, loaded_pluck:, nullable: fresh.remarks.nil? }
    raise "Unexpected attribute alias results" unless actual.values.all?
    reserved = [ActiveRecord::Base, ApplicationRecord].flat_map do |klass|
      klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
    end.map(&:to_s).uniq.sort
    actual.merge(reserved:)
  end

  class Tag < ActiveRecord::Base
    self.table_name = "conformance_tags"
    belongs_to :parcel, class_name: "ModelQueryConformance::Parcel"
  end

  class Note < ActiveRecord::Base
    self.table_name = "conformance_notes"
    belongs_to :subject, polymorphic: true
  end

  class Tally < ActiveRecord::Base
    self.table_name = "conformance_tallies"
  end

  # A model that replaces a column reader keeps Active Record's writer and [].
  class Board < ActiveRecord::Base
    self.table_name = "conformance_tallies"
    def marks_count = -1
  end

  # counter_cache: and touch: write the parent; the reader still gives the parent.
  class Mark < ActiveRecord::Base
    self.table_name = "conformance_marks"
    belongs_to :tally, class_name: "ModelQueryConformance::Tally", counter_cache: :marks_count, touch: true
  end

  class TypedOwner < ActiveRecord::Base
    self.table_name = "conformance_typed_owners"
    Id = Class.new(TypedId)
    attribute :id, Id.type
    has_many :notes, as: :subject, class_name: "ModelQueryConformance::Note"
  end

  def self.polymorphic_association(shelf, keeper)
    direct = Note.create!(subject: shelf)
    unrelated = Note.create!(subject: keeper)
    specialized = SpecialShelf.create!
    sti = Note.create!(subject: specialized)
    missing = Note.new(subject_type: keeper.class.polymorphic_name, subject_id: Keeper.maximum(:id) + 1)
    typed = TypedOwner.create!
    raw = Note.create!(subject_type: TypedOwner.polymorphic_name, subject_id: typed.id.value)
    unknown_tag_raises = begin
      Note.new(subject_type: "MissingPolymorphicModel", subject_id: 1).subject
      false
    rescue NameError => error
      error.name == :MissingPolymorphicModel
    end
    actual = {
      same_numeric_key: direct.subject_id == unrelated.subject_id,
      inverse_separates_tags: shelf.notes.map(&:id) == [direct.id],
      target_without_inverse: unrelated.reload.subject == keeper,
      sti_stores_base_tag: sti.subject_type == Shelf.polymorphic_name && sti.reload.subject.instance_of?(SpecialShelf),
      missing_target: Note.new.subject.nil? && missing.subject.nil?,
      unknown_tag_raises:,
      typed_key_forward: raw.reload.subject == typed,
      typed_key_inverse_misses: typed.notes.empty?,
      typed_key_assignment_missing: Note.new(subject: typed).subject_id.nil?
    }
    raise "Unexpected polymorphic association results" unless actual.values.all?
    actual
  end

  def self.through_association(shelf, keeper)
    selected = shelf.parcels.create!(keeper:, label: "selected")
    direct = selected.tags.create!(description: "chosen")
    other_parcel = Shelf.create!.parcels.create!(keeper:, label: "other")
    other_parcel.tags.create!(description: "chosen")
    empty = Shelf.create!.tags.empty?
    result = shelf.tags.where(description: "chosen").where.not(id: 0).limit(1)
    before = Tag.count
    write_blocked = begin
      shelf.tags.create!(description: "unsupported", parcel: selected)
      false
    rescue ActiveRecord::HasManyThroughCantAssociateThroughHasOneOrManyReflection
      Tag.count == before
    end
    actual = { empty:, direct: shelf.tags.first! == direct, filtered: result.first! == direct && result.model == Tag,
      owner_filter: shelf.tags.pluck(:id) == [direct.id], write_blocked: }
    # A query of the association is a relation of the target, so delete_all
    # deletes the rows it selects with one statement and gives their count.
    gone = selected.tags.create!(description: "gone")
    actual[:deleted] = shelf.tags.where(description: "gone").delete_all == 1 && !Tag.exists?(gone.id) && Tag.exists?(direct.id)
    raise "Unexpected has_many through results" unless actual.values.all?
    actual
  end

  def self.association_block(shelf, nested)
    nested.update!(amount: Money.new(19))
    proxy = shelf.priced_parcels
    evidence = {
      owner: proxy.method(:packed_total).owner == Shelf::PricedParcelsAssociationExtension,
      proxy: proxy.packed_total,
      filtered: proxy.where(id: nested.id).packed_total,
      empty: Shelf.create!.priced_parcels.packed_total,
      none: proxy.none.packed_total,
      independent: Parcel.where(id: nested.id).respond_to?(:packed_total)
    }
    raise "Unexpected association block results" unless evidence == {
      owner: true, proxy: Money.new(19), filtered: Money.new(19), empty: Money.new(0), none: 0, independent: false
    }
    evidence.transform_values { _1.is_a?(Money) ? ["Money", _1.cents] : _1 }
  end

  def self.integer_enums(nested, single, shelf)
    raise "Unexpected integer enum default" unless nested.stage == "queued"
    nested.update!(stage: :dispatched)
    encoded = nested.read_attribute_before_type_cast("stage")
    raise "Unexpected integer enum query" unless encoded == 1 && nested.reload.stage == "dispatched" &&
      Parcel.where(id: nested.id, stage: [0, :dispatched]).pluck(:stage) == ["dispatched"]

    Parcel.where(id: single.id).update_all(stage: 99)
    unknown = Parcel.where(id: single.id, stage: 99).pluck(:stage)
    raise "Unexpected legacy integer decode" unless unknown == [nil] && single.reload.stage.nil?

    nested.delivery = :final_stop
    assigned = nested.delivery
    nested.save!
    stored = nested.read_attribute_before_type_cast("delivery")
    reloaded = nested.reload.delivery
    selected = Parcel.where(id: nested.id, delivery: :final_stop).pluck(:delivery)
    raise "Unexpected shared code result" unless assigned == "final_stop" && stored == 20 &&
      reloaded == "first_stop" && selected == ["first_stop"]

    loaded = shelf.parcels.reload
    member = loaded.to_a.find { _1.id == nested.id }
    member.delivery = :final_stop
    raise "Loaded enum pluck did not retain the assigned label" unless loaded.pluck(:delivery).include?("final_stop")
    nested.update!(delivery: :recalled)
    negative = nested.read_attribute_before_type_cast("delivery")
    raise "Unexpected negative integer code" unless negative == -4 && nested.reload.delivery == "recalled"
    # A label string, its symbol, and the stored code are different inputs
    # and the same label on the way out. Nil clears a nullable enum. A
    # symbol or a decimal string that is not a label is refused.
    nested.phase = "packed"
    nested.save!
    label_string = nested.reload.phase == "packed" && nested.read_attribute_before_type_cast("phase") == "p"
    nested.phase = :ready
    nested.save!
    label_symbol = nested.reload.phase == "ready" && nested.read_attribute_before_type_cast("phase") == "r"
    nested.phase = "r"
    nested.save!
    stored_code = nested.reload.phase == "ready" && nested.read_attribute_before_type_cast("phase") == "r"
    nested.delivery = nil
    nested.save!
    cleared = nested.reload.delivery.nil?
    refused_symbol = begin
      nested.phase = :missing_label
      false
    rescue ArgumentError
      true
    end
    refused_code = begin
      nested.stage = "1"
      false
    rescue ArgumentError
      true
    end
    forms = { label_string:, label_symbol:, stored_code:, cleared:, refused_symbol:, refused_code: }
    raise "Enum forms were not distinct #{forms}" unless forms.values.all?
    { encoded:, unknown:, assigned:, stored:, reloaded:, selected:, loaded_label: member.delivery, negative:, forms: }
  end

  def self.run(concern_sources:, sti_sources:, singular_sources:, through_sources:, polymorphic_sources:, delegation_sources:,
    alias_sources:, nested_sources:, iteration_sources:, ordered_sources:, datetime_sources:, validation_sources:,
    construction_sources: false)
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define do
      if validation_sources
        create_table :conformance_validations do |table|
          table.string :label
          table.string :code
        end
      end
      if datetime_sources
        create_table :conformance_datetime_records do |table|
          table.datetime :observed_at
          table.datetime :required_at, null: false
        end
      end
      create_table :conformance_shelves do |table|
        table.string :type
      end
      create_table :conformance_keepers
      create_table :conformance_parcels do |table|
        table.integer :shelf_id, null: false
        table.integer :keeper_id, null: false
        table.string :label, null: false
        table.text :description
        table.string :phase, null: false, default: "r"
        table.integer :stage, null: false, default: 0
        table.integer :delivery
        table.integer :amount
        table.datetime :seen_at
      end
      create_table :conformance_tags do |table|
        table.integer :parcel_id, null: false
        table.string :description
      end
      create_table :conformance_notes do |table|
        table.string :subject_type, null: false
        table.integer :subject_id, null: false
      end
      create_table :conformance_typed_owners
      create_table :conformance_tallies do |table|
        table.integer :marks_count, null: false, default: 0
        table.datetime :updated_at
      end
      create_table :conformance_marks do |table|
        table.integer :tally_id, null: false
      end
    end
    shelf = Shelf.create!
    keeper = Keeper.create!
    tally = Tally.create!(updated_at: Time.at(0))
    mark = Mark.create!(tally:)
    raise "Counter or touch changed the reader" unless Mark.find(mark.id).tally.instance_of?(Tally) &&
      tally.reload.marks_count == 1 && tally.updated_at > Time.at(0)
    construction = construction(shelf, keeper) if construction_sources
    concern = concern(shelf, keeper) if concern_sources
    inherited_scope = inherited_scope(shelf) if concern_sources && sti_sources
    single = Parcel.create!(shelf:, keeper:, label: "base")
    batch = Parcel.create!([{ shelf:, keeper:, label: "first" }, { shelf:, keeper:, label: "second" }])
    zoned = Time.find_zone!("UTC").at(0)
    nested = shelf.parcels.create!(keeper:, label: "nested", seen_at: zoned)
    raise "Zoned timestamp did not round-trip" unless nested.reload.seen_at.to_i.zero?
    nested_batch = shelf.parcels.create!([{ keeper:, label: "blocked" }, { keeper:, label: "ordinary" }])
    raise "Wrong construction result" unless [single, nested, *batch, *nested_batch].all? { _1.instance_of?(Parcel) && _1.persisted? } &&
      batch.size == 2 && nested_batch.size == 2 && nested.shelf == shelf
    observed = Parcel.observed
    filtered = observed.where(keeper:).newest_first
    scope = {
      scoped: observed.model == Parcel && observed.count == 1,
      filtered: filtered.model == Parcel && filtered.count == 1 && filtered.first! == nested,
      method_owner_anonymous: observed.method(:newest_first).owner.name.nil?,
      independent: Parcel.where(keeper:).respond_to?(:newest_first),
      fallback: Parcel.fallback.count == Parcel.count,
      # A scope is also called on a relation, and narrows that relation.
      chained: Parcel.where(keeper:).observed.model == Parcel && Parcel.where(label: "missing").observed.count.zero?,
      # A public class method is also called on a relation, scoped to it.
      class_method: Parcel.where(label: "missing").labelled.count.zero? && Parcel.where(keeper:).labelled.model == Parcel
    }
    raise "Unexpected named scope results" unless scope == {
      scoped: true, filtered: true, method_owner_anonymous: true, independent: false, fallback: true, chained: true, class_method: true
    }
    scoped = shelf.parcels.where(keeper:, label: "nested")
    # A Symbol is the string of its name for a string column, and a hash
    # under the model's own table name holds that table's columns.
    keyed = {
      symbol: Parcel.where(label: :nested).ids == Parcel.where(label: "nested").ids && Parcel.where(label: :nested).exists?,
      table: Parcel.where(conformance_parcels: { label: "nested" }).ids == Parcel.where(label: "nested").ids,
      negated_table: Parcel.where.not(conformance_parcels: { label: "nested" }).ids.sort == Parcel.where.not(label: "nested").ids.sort,
      # A String key names a column, or a table's column after a dot.
      string_key: Parcel.where("label" => "nested").ids == Parcel.where(label: "nested").ids &&
        Parcel.where("conformance_parcels.label" => "nested").ids == Parcel.where(label: "nested").ids
    }
    board = Board.new.tap { _1.marks_count = 3 }
    # A datetime column takes a DateTime, which Active Support converts to
    # the same instant.
    keyed[:datetime_write] = Tally.new(updated_at: DateTime.new(2020, 1, 2, 3, 4, 5)).updated_at.to_i == Time.utc(2020, 1, 2, 3, 4, 5).to_i
    # A string column casts a Symbol it is given to the Symbol's name.
    keyed[:symbol_write] = Parcel.new(label: :written).label == "written" &&
      Parcel.new.tap { _1.label = :assigned }.label == "assigned"
    keyed[:index] = nested[:label] == nested.label && nested[:remarks] == nested.description && nested[:phase] == nested.phase &&
      nested[:label].is_a?(String) && board[:marks_count] == 3 && board.marks_count == -1
    # A column's ? answers true or false only: nil, zero, and a blank string
    # are false. It reads through the reader, so a replaced reader counts.
    keyed[:predicate] = [Tally.new(marks_count: nil).marks_count?, Tally.new(marks_count: 0).marks_count?,
      Tally.new(marks_count: 2).marks_count?, Parcel.new(label: " ").label?, nested.label?, Tally.new.updated_at?,
      board.marks_count?] == [false, false, true, false, true, false, true]
    # Each column's dirty predicates answer true or false, with or without
    # the from: and to: options, before and after a save.
    dirty = Tally.create!(marks_count: 1)
    dirty.marks_count = 2
    before = [dirty.marks_count_changed?, dirty.marks_count_changed?(from: 1), dirty.marks_count_changed?(to: 3),
      dirty.will_save_change_to_marks_count?, dirty.will_save_change_to_marks_count?(from: 1, to: 2), dirty.updated_at_changed?]
    dirty.save!
    after = [dirty.marks_count_changed?, dirty.marks_count_previously_changed?, dirty.marks_count_previously_changed?(from: 2),
      dirty.saved_change_to_marks_count?, dirty.saved_change_to_marks_count?(to: 2), dirty.id_previously_changed?]
    keyed[:dirty] = before == [true, true, false, true, true, false] && after == [false, true, false, true, true, false] &&
      (before + after).all? { _1 == true || _1 == false }
    raise "Unexpected keyed query results" unless keyed.values.all?
    # A finite range binds its ends, an endless range leaves one end nil,
    # and a set is the array handler. where(shelf: shelf) is the parent's
    # id. A string range on an integer column is cast, so it is not the text.
    other_shelf = ModelQueryConformance::Shelf.create!
    timed = Parcel.create!(keeper: nested.keeper, shelf: nested.shelf, label: "timed", seen_at: Time.utc(2025, 2, 1))
    where_values = {
      range: Parcel.where(id: nested.id..nested.id).ids == [nested.id],
      outside: Parcel.where(id: (Parcel.maximum(:id) + 1)..(Parcel.maximum(:id) + 1)).none?,
      endless: Parcel.where(id: nested.id..).ids.include?(nested.id),
      set: Parcel.where(id: Set[nested.id]).ids == [nested.id],
      empty_set: Parcel.where(id: Set.new).none?,
      association: Parcel.where(shelf: shelf).ids.sort == Parcel.where(shelf_id: shelf.id).ids.sort,
      association_set: Parcel.where(shelf: Set[shelf]).ids.sort == Parcel.where(shelf_id: shelf.id).ids.sort,
      other_association: !Parcel.where(shelf: other_shelf).ids.include?(nested.id),
      nil_association: Parcel.where(shelf: nil).none?,
      cast_range: !Parcel.where(id: "a".."z").ids.include?(nested.id),
      # A range of times on a datetime column binds its ends the same way,
      # with either end left open.
      time_range: Parcel.where(seen_at: Time.utc(2025, 1, 31)..Time.utc(2025, 2, 2)).ids.include?(timed.id) &&
        !Parcel.where(seen_at: ...Time.utc(2025, 2, 1)).ids.include?(timed.id) &&
        Parcel.where(seen_at: Time.utc(2025, 1, 31)..).ids.include?(timed.id) &&
        Parcel.where(seen_at: ..Time.utc(2025, 2, 1).in_time_zone("Tokyo")).ids.include?(timed.id),
      # Any value that answers id is replaced by its id first, so a record
      # matches its own id in an integer column.
      record_id: Parcel.where(id: nested).ids == [nested.id] && Parcel.where(shelf_id: nested.shelf).ids.include?(nested.id)
    }
    raise "Unexpected where values #{where_values}" unless where_values.values.all?
    # An inner join drops a row whose parent is gone. A left join keeps
    # the row and the parent's id is NULL. A loaded association can still
    # answer the deleted parent; a fresh read cannot.
    parent = ModelQueryConformance::Shelf.create!
    child = Parcel.create!(shelf: parent, keeper:, label: "joined")
    loaded = Parcel.find(child.id)
    cached_parent = loaded.shelf
    parent.delete
    joins = {
      inner: Parcel.joins(:shelf).where(id: child.id).none?,
      left: Parcel.left_joins(:shelf).where(id: child.id).exists?,
      outer: Parcel.left_outer_joins(:shelf).where(id: child.id).exists?,
      alias_method: ActiveRecord::Relation.instance_method(:left_joins).original_name == :left_outer_joins,
      distinct: Parcel.left_outer_joins(:shelf).distinct.model == Parcel,
      orphan_pluck: Parcel.left_joins(:shelf).where(id: child.id).pluck("conformance_shelves.id") == [nil],
      cached: cached_parent&.id == parent.id,
      fresh: Parcel.find(child.id).shelf.nil?,
      string_join: Parcel.joins("LEFT OUTER JOIN conformance_shelves ON conformance_shelves.id = conformance_parcels.shelf_id")
        .where(id: child.id).exists?
    }
    child.destroy
    raise "Unexpected joins #{joins}" unless joins.values.all?
    # A collection answers any? without a block from the rows, and select
    # with columns as a query, not an Array.
    raise "Unexpected collection any? or select" unless shelf.parcels.any? == true && Shelf.create!.parcels.any? == false &&
      shelf.parcels.select(:id).is_a?(ActiveRecord::Relation)
    negated = shelf.parcels.where.not(label: "missing")
    followup = negated.order(label: :desc).limit(1).includes(:keeper)
    extension = {
      chained: followup.heading,
      proxy: shelf.parcels.heading, filtered: scoped.heading, negated: negated.heading,
      independent: Parcel.where(label: "nested").respond_to?(:heading), array: shelf.parcels.to_a.respond_to?(:heading)
    }
    raise "Unexpected association extension" unless extension == {
      chained: "Shelf parcels", proxy: "Shelf parcels", filtered: "Shelf parcels", negated: "Shelf parcels", independent: false, array: false
    }
    base_query = Parcel.where(shelf_id: shelf.id, keeper_id: keeper.id)
    iteration = iteration(base_query, shelf.parcels) if iteration_sources
    ordered = ordered_finders([single, nested, *batch], shelf.parcels) if ordered_sources
    unfiltered = shelf.parcels.where({})
    raise "Wrong relation result" unless [scoped, base_query, unfiltered].all? { _1.is_a?(ActiveRecord::Relation) && _1.model == Parcel }
    raise "Unexpected empty-argument where" unless shelf.parcels.where.is_a?(ActiveRecord::QueryMethods::WhereChain)
    # A String is a SQL fragment, alone or with positional or named binds,
    # on a model, an association and after where.not.
    fragments = [Parcel.where("label = 'nested'"), Parcel.where("label = ?", "nested"), Parcel.where("label = :label", label: "nested"),
      shelf.parcels.where("label = ?", "nested"), Parcel.where.not("label = ?", "missing").where(label: "nested")]
    raise "Unexpected SQL fragment where" unless fragments.all? { _1.is_a?(ActiveRecord::Relation) && _1.model == Parcel && _1.map(&:label).uniq == ["nested"] }
    complement = shelf.parcels.where.not(label: ["missing", "rollback"]).order(label: :desc).limit(1)
    raise "Unexpected negated query result" unless complement.model == Parcel && complement.exists? &&
      complement.to_a.size == 1 && !shelf.parcels.where.not(label: "nested").where(label: "nested").exists?
    raise "Wrong predicate result" unless scoped.exists? == true && base_query.where(label: "missing").exists? == false

    ready = nested.reload.phase
    nested.update!(phase: :packed)
    encoded = nested.read_attribute_before_type_cast("phase")
    selected = shelf.parcels.where(phase: ["packed", :ready]).includes(:keeper)
    raise "Unexpected pluck or included model" unless selected.model == Parcel && selected.where(label: "nested").first! == nested &&
      selected.where(label: "nested").pluck(:phase) == ["packed"] && selected.where(label: "missing").pluck(:phase) == []
    raise "Unexpected enum round trip" unless ready == "ready" && encoded == "p" && nested.reload.phase == "packed"
    block_extension = association_block(shelf, nested)
    Parcel.where(id: single.id).update_all(phase: "legacy")
    legacy = Parcel.where(phase: :legacy).pluck(:phase)
    raise "Unexpected legacy decode" unless legacy == [nil] && single.reload.phase.nil?
    integer = integer_enums(nested, single, shelf)
    collection = shelf.parcels.load
    collection.build
    missing_label = collection.pluck(:label).include?(nil)
    raise "Unsaved collection value did not appear in pluck" unless missing_label
    # Two columns come back in the order asked for. A repeated column is
    # present twice. A column with no value is nil inside the pair.
    ordered_pair = Parcel.where(id: nested.id).pluck(:label, :description)
    flipped = Parcel.where(id: nested.id).pluck(:description, :label)
    duplicate = Parcel.where(id: nested.id).pluck(:label, :label)
    blank_row = Parcel.create!(shelf:, keeper:, label: "blank")
    blank = Parcel.where(id: blank_row.id).pluck(:seen_at, :label)
    pluck_rows = {
      ordered: ordered_pair == [[nested.label, nil]],
      flipped: flipped == [[nil, nested.label]],
      duplicate: duplicate == [[nested.label, nested.label]],
      nil_kept: blank == [[nil, "blank"]]
    }
    raise "Unexpected pluck rows #{pluck_rows}" unless pluck_rows.values.all?

    destroyed = scoped.destroy_all
    retained = base_query.where(label: "blocked").destroy_all
    raise "Unexpected destruction results" unless destroyed == [nested] && destroyed.first.destroyed? &&
      retained == [nested_batch.first] && !retained.first.destroyed? && Parcel.exists?(retained.first.id)
    rollback = shelf.parcels.create!(keeper:, label: "rollback")
    raise "Expected unpersisted record after rollback" unless rollback.instance_of?(Parcel) && !rollback.persisted? &&
      !Parcel.where(label: "rollback").exists?
    singular = singular_association(shelf) if singular_sources
    through = through_association(shelf, keeper) if through_sources
    polymorphic = polymorphic_association(shelf, keeper) if polymorphic_sources
    delegation = missing_delegation if delegation_sources
    attribute_alias = attribute_alias(shelf, keeper) if alias_sources
    nested_observation = nested_attributes(keeper) if nested_sources
    reserved_relation_methods = [ActiveRecord::Relation, ActiveRecord::Associations::CollectionProxy].flat_map do |klass|
      klass.instance_methods + klass.private_instance_methods + klass.protected_instance_methods
    end.map(&:to_s).uniq.sort
    { single: single.class.name, array: batch.map { _1.class.name }, association_single: nested.class.name,
      association_array: nested_batch.map { _1.class.name }, model: scoped.model.name,
      exists: [true, false], negated: complement.model.name, extension:, block_extension:, scope:, concern:,
      inherited_scope:, singular:, through:, polymorphic:, delegation:, attribute_alias:, nested_attributes: nested_observation,
      reserved_relation_methods:, keyed_queries: keyed, where_values:, joins:, pluck_rows:, relation_iteration_observation: iteration, ordered_finder_observation: ordered,
      datetime_observation: (datetime if datetime_sources),
      validation_observation: (validation if validation_sources), construction_observation: construction, factory_observation: factory,
      string_builder_observation: string_builder,
      destroyed: [destroyed.first.destroyed?, retained.first.destroyed?],
      rollback_class: rollback.class.name, rollback_persisted: rollback.persisted?,
      enum: { ready:, encoded:, legacy:, missing_label:, integer: } }
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  if plan["unresolved"]
    puts JSON.pretty_generate(plan)
  else
    matched = plan.fetch("sources").all? do |path, row|
      gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
      gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    concern_sources = plan.fetch("sources").key?("lib/active_support/concern.rb")
    sti_sources = %w[lib/active_record/inheritance.rb lib/active_record/core.rb].all? { plan.fetch("sources").key?(_1) }
    singular_sources = plan.fetch("sources").key?("lib/active_record/associations/singular_association.rb")
    through_sources = plan.fetch("sources").key?("lib/active_record/associations/through_association.rb")
    polymorphic_sources = plan.fetch("sources").key?("lib/active_record/associations/belongs_to_polymorphic_association.rb")
    delegation_sources = plan.fetch("sources").key?("lib/active_support/delegation.rb")
    alias_sources = plan.fetch("sources").key?("lib/active_record/attribute_methods.rb")
    nested_sources = plan.fetch("sources").key?("lib/active_record/nested_attributes.rb")
    result = if matched
               ModelQueryConformance.run(concern_sources:, sti_sources:, singular_sources:, through_sources:, polymorphic_sources:,
                 delegation_sources:, alias_sources:, nested_sources:, iteration_sources: plan["relation_iteration"],
                 ordered_sources: plan["ordered_finders"], datetime_sources: plan["datetime"],
                 validation_sources: plan["validation"], construction_sources: plan["construction"]).merge(plan).tap do |observed|
                   observed[:primary_abstract_observation] = ModelQueryConformance.primary_abstract_class if plan["primary_abstract_class"]
                 end
             else
               { unresolved: "Active Record query conformance source mismatch" }
             end
    puts JSON.pretty_generate(result)
  end
end

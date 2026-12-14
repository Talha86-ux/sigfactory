# frozen_string_literal: true

# Boot only the shop in its own bundle. Attribute definitions by file, including
# methods a dependency adds to a class owned by a different library.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require_relative "../dependencies/dependency_observation"
include DependencyObservation

report = JSON.parse(File.read(ARGV.fetch(0)))
raise "Different lock" unless report.fetch("lock") == Digest::SHA256.file(Rails.root.join("Gemfile.lock")).hexdigest
raise "Expected in-memory SQLite" unless ActiveRecord::Base.connection_db_config.database == ":memory:"

ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
Rails.application.eager_load!

def association_observations
  require "rbs"
  require "rbs/test"
  path = Rails.root.join("sig/sigfactory/order.rbs")
  _, _, declarations = RBS::Parser.parse_signature(path.read)
  order_decl = declarations.find { _1.name.to_s == "::Order::_Record" }
  checker = RBS::Test::TypeCheck.new(self_class: Order, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                    sample_size: 1, unchecked_classes: [])
  accepts = lambda do |name, value|
    method = order_decl.members.find { |m| m.is_a?(RBS::AST::Members::MethodDefinition) && m.name == name }
    checker.value(value, method.overloads.fetch(0).method_type.type.return_type)
  end

  customer = Customer.create!(name: "Sample")
  order = Order.create!(customer:, total: Money.new(100))
  order.reload
  raise unless order.customer == customer && order.coupon.nil?
  raise unless accepts.call(:customer, order.customer) && accepts.call(:coupon, order.coupon)
  restricted = Class.new(Order) do
    belongs_to :visible_customer, -> { where(id: nil) }, class_name: "Customer", foreign_key: :customer_id
  end
  Object.const_set(:RestrictedOrder, restricted)
  raise unless restricted.find(order.id).visible_customer.nil?
  order.customer = nil
  raise unless order.persisted? && order.customer.nil? && order.changed?
  order.reload
  raise unless order.customer == customer
  raise unless accepts.call(:customer, nil)
  raise if accepts.call(:customer, order)
  customer.delete
  raise unless order.customer == customer
  fresh = Order.find(order.id)
  raise unless fresh.persisted? && !fresh.changed? && fresh.customer_id && fresh.customer.nil?

  raise unless accepts.call(:customer, fresh.customer)
  # A required belongs_to is nil before the first save, and saving without
  # it fails. The reader was already nil. optional: false does not change that.
  built = Order.new
  raise unless !built.persisted? && built.customer.nil? && built.coupon.nil?
  raise if built.save
  raise unless built.customer.nil?
  draft = Order.new(customer:, total: Money.new(100))
  raise unless !draft.persisted? && draft.customer == customer
  # coupon_id may be null. Deleting the coupon leaves the id and a nil reader
  # on a fresh find. customer_id is NOT NULL and still holds the id after the
  # customer row is gone, and the reader is nil just the same.
  coupon = Coupon.create!(code: "SAVE10", percent: 10)
  order.update!(coupon:)
  raise unless order.reload.coupon == coupon && order.coupon_id
  coupon.delete
  raise unless order.coupon == coupon
  reread = Order.find(order.id)
  raise unless reread.coupon_id && reread.coupon.nil?
  order.update!(coupon: nil)
  raise unless order.reload.coupon_id.nil? && order.coupon.nil?
  raise unless Order.columns_hash["customer_id"].null == false && fresh.customer_id
  raise unless Order.columns_hash["coupon_id"].null == true
  { assigned_nil: true, reload_restored: true, hidden_by_scope: true, cached_target_after_delete: true,
    missing_target_after_fresh_find: true, unsaved: true, save_refused: true,
    optional_null: true, verified_nilable_reader: "Order#customer" }
end

def check_override(readers, source)
  require "rbs"
  require "rbs/test"
  sample = readers[:widened].find { _1[:base].last(3) == ["Mime::Type", false, "all?"] }
  raise "Missing Mime::AllType override" unless sample.fetch(:children).any? { _1[2] == "Mime::AllType" }

  checker = RBS::Test::TypeCheck.new(self_class: Mime::Type, builder: RBS::DefinitionBuilder.new(env: RBS::Environment.new),
                                    sample_size: 1, unchecked_classes: [])
  direct = source.fetch(sample[:base]).first.fetch("rbs")
  types = [direct, sample.fetch(:rbs)].map do |text|
    RBS::Parser.parse_signature(text).last.first.members.first.overloads.first.method_type.type.return_type
  end
  raise unless Mime::ALL.is_a?(Mime::Type)
  values = [Mime[:html].all?, Mime::ALL.all?]
  raise unless values == [false, true]
  raise unless types.map { |type| values.map { |value| checker.value(value, type) } } == [[true, false], [true, true]]
  raise if checker.value(nil, types.last)
end

observed, unattributed, parents, owners, scopes = snapshot(report.fetch("gems"))
observed = observed.map { _1.transform_keys(&:to_s) }
written = report.fetch("gems").flat_map do |row|
  row.fetch("methods").map { _1.merge("gem" => row.fetch("name")) }
end
runtime = observed.group_by { key(_1) }
source = written.group_by { key(_1) }
matches = source.keys & runtime.keys
ambiguous, unique = matches.partition { |k| source[k].size != 1 || runtime[k].size != 1 }
different = unique.select { |k| source[k].first["parameters"] != runtime[k].first["parameters"] }
require_relative "../returns/guard_selection"
guarded = GuardSelection.audit(report.fetch("gems"), written, observed)
warn guarded[:summary].inspect
extra = guarded[:rows].reject { _1["rejection"] }.group_by { key(_1) }
ordinary_only = runtime.keys - matches
source = source.merge(extra)
readers = audit_readers(source, runtime, unique + extra.keys, parents)
readers[:gaps] = dispatch_gaps(readers, source, scopes)
check_override(readers, source)
summary = { widened_readers: readers[:widened].size, matched_readers: readers[:matched].size, unresolved_readers: readers[:unresolved].size,
            differing_overrides: readers[:conflicts].size, observed: observed.size, source: written.size, unique: unique.size, parameter_differences: different.size,
            ambiguous_keys: ambiguous.size, source_only_keys: (source.keys - matches - extra.keys).size,
            runtime_only_keys: (runtime.keys - matches).size, unattributed: }
require_relative "../returns/forwarding"
forwarding = Forwarding.check
probed = forwarding.fetch(:keyword_tags) + [forwarding.fetch(:delegate)]
raise "Review changed parameter differences" unless different.map { _1.last(3) }.tally == probed.tally

forwarding.fetch(:keyword_tags).each do |signature|
  k = different.find { _1.last(3) == signature }
  reflected = runtime.fetch(k).first.fetch("parameters")
  expected = source.fetch(k).first.fetch("parameters")
  tag = ["keyrest", "**"]
  raise "Unexpected keyword metadata on #{signature}" unless reflected.count(tag) == 1 && reflected - [tag] == expected
end
require_relative "../returns/projection_conformance"
require_relative "../returns/literal_conformance"
require_relative "../returns/branch_conformance"
require_relative "../returns/indexed_conformance"
require_relative "../returns/dependency_tuple_conformance"
require_relative "../returns/receiver_conformance"
require_relative "../returns/dependency_storage_conformance"
named_scopes = scopes.invert
projections = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  ProjectionConformance.verify(k, evidence, named_scopes) if evidence.key?("projection")
end
literals = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  next if evidence.key?("projection") || evidence["receiver"] || evidence["branches"] || evidence["tuple"] || evidence["record"] || evidence["indexed"]
  LiteralConformance.verify(k, evidence, named_scopes) if evidence["formals"] || evidence["empty_body"] || evidence["flow"]
end
receiver_returns = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  ReceiverConformance.verify(k, evidence, named_scopes) if evidence["receiver"]
end
branches = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  BranchConformance.verify(k, evidence, named_scopes) if evidence["branches"]
end
tuples = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  DependencyTupleConformance.verify(k, evidence, named_scopes) if evidence["tuple"]
end
records = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  DependencyTupleConformance.verify(k, evidence, named_scopes) if evidence["record"]
end
indices = readers[:matched].filter_map do |k|
  evidence = source.fetch(k).first.fetch("evidence")
  IndexedConformance.verify(k, evidence, named_scopes) if evidence["indexed"]
end
summary[:checked_indexed_returns] = indices.count { _1[:cases].positive? }
summary[:checked_record_returns] = records.count { _1.fetch(:cases).positive? }
summary[:checked_tuple_returns] = tuples.count { _1.fetch(:cases).positive? }
summary[:checked_local_returns] = (literals + projections).count { _1[:flow] && _1[:cases].positive? }
summary[:checked_branch_returns] = branches.count { _1.fetch(:cases).positive? }
stored = DependencyStorageConformance.verify(report.fetch("gems"), named_scopes, scopes)
summary[:checked_constructors] = stored.count { !_1["rejection"] }
summary[:checked_receiver_returns] = receiver_returns.count { _1.fetch(:cases).positive? }
summary[:checked_projections] = projections.size
summary[:checked_literals] = literals.count { _1.fetch(:cases).positive? }
summary[:checked_empty_bodies] = literals.count { _1[:empty_body] && _1.fetch(:cases).positive? }
warn summary.inspect
puts JSON.generate({ inventory_sha256: Digest::SHA256.file(ARGV.fetch(0)).hexdigest, owners:, lock: report.fetch("lock"), summary:, projections:, literals:, receiver_returns:, branches:, tuples:, records:, indices:, stored:, readers:, observed:, ambiguous:, different:,
                     source_only: source.keys - matches - extra.keys, runtime_only: ordinary_only, guarded:,
                     forwarding:, associations: association_observations })

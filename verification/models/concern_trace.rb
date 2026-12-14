# frozen_string_literal: true

# Capture Concern installation before eager loading, then test every direct
# and inherited model host. Never infer a shared capability from one host.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "digest"
require "json"

source_location = lambda do |gem_name, method|
  gem = Gem.loaded_specs.fetch(gem_name)
  file, line = method.source_location
  { gem: gem.full_name, owner: method.owner.name, name: method.name,
    path: file.delete_prefix("#{gem.full_gem_path}/"), line:, parameters: method.parameters,
    digest: Digest::SHA256.file(file).hexdigest }
end

raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
events = []
trace = TracePoint.new(:b_call, :call) do |t|
  next unless t.path.start_with?("#{Rails.root}/app/models/")
  next unless t.path.end_with?("/printable.rb", "/labelled.rb")
  receiver = t.self
  role, host = case receiver
  when Class then ["class", receiver.name]
  when Module then ["module", receiver.name]
  when ActiveRecord::Relation then ["relation", receiver.model.name]
  else ["instance", receiver.class.name]
  end
  events << { path: t.path.delete_prefix("#{Rails.root}/"), line: t.lineno, role:, host:, method: t.method_id }
end

trace.enable(target_thread: Thread.current) do
  Rails.application.eager_load!
  customer = Customer.create!(name: "example")
  [nil, "a", "m", "z"].each { |note| Order.create!(customer:, note:) }
  raise unless Order.printable_count == 3 && Order.printable.map(&:note).sort_by(&:to_s) == [nil, "a", "m"]
  raise unless Order.first!.tally == "pending of 3" && Order.last!.heading == "pending z"
  Coupon.create!(code: "plain", percent: 10)
  GiftCoupon.create!(code: "gift", percent: 5)
  [Customer, Coupon, GiftCoupon].each do |host|
    raise unless host.newest_first.model == host && host.newest_first.ids == host.ids.sort.reverse
    raise unless host.label_prefix.instance_of?(String) && host.new.label == "#{host.label_prefix} "
    record = host.first!
    raise unless record.label == "#{host.label_prefix} #{record.id}"
    raise if host.respond_to?(:printable_count) || record.respond_to?(:tally)
  end
end

concerns = [Labelled, Order::Printable].map do |mod|
  raise unless mod.singleton_class.ancestors.include?(ActiveSupport::Concern)
  file, line = mod.instance_variable_get(:@_included_block).source_location
  path = file.delete_prefix("#{Rails.root}/")
  local = events.select { _1[:path] == path }
  direct = local.select { _1[:line] == line && _1[:role] == "class" }.map { _1[:host] }.sort
  class_mod = mod.const_get(:ClassMethods, false)
  raise unless local.any? { _1[:role] == "module" && _1[:host] == class_mod.name }
  hosts = ApplicationRecord.descendants.select { _1 < mod }.sort_by(&:name).map do |host|
    host.define_attribute_methods
    raise unless host.singleton_class.ancestors.include?(class_mod)
    raise unless mod.public_instance_methods(false).all? { host.public_instance_method(_1).owner == mod }
    raise unless class_mod.public_instance_methods(false).all? { host.public_method(_1).owner == class_mod }
    raise unless local.any? { _1[:role] == "relation" && _1[:host] == host.name }
    raise unless direct.include?(host.name) || host.ancestors.any? { direct.include?(_1.name) }
    attrs = host.attribute_types.to_h do |name, type|
      key = type.id_class.name if type.instance_of?(TypedId::Type)
      [name, { type: type.class.name, key:, null: host.columns_hash[name]&.null }]
    end
    { name: host.name, parent: host.superclass.name, attributes: attrs }
  end
  { name: mod.name, path:, digest: Digest::SHA256.file(file).hexdigest, direct:, hosts:, events: local.uniq,
    instance: mod.public_instance_methods(false).sort, singleton: class_mod.public_instance_methods(false).sort }
end

# Mutating a shared concern to use a Customer-only reader would pass on
# one host and fail on two others. Check without modifying the concern.
failures = [Customer, Coupon, GiftCoupon].filter_map do |host|
  host.first!.email
  nil
rescue NoMethodError => e
  raise unless e.name == :email
  host.name
end
raise unless failures == %w[Coupon GiftCoupon]
model_name_translation = I18n.with_locale(:en) do
  fallback = Coupon.label_prefix
  backend = I18n::Backend::Simple.new
  backend.store_translations(:en, activerecord: { models: { coupon: ["alternate", "copy"] } })
  original = I18n.backend
  begin
    I18n.backend = backend
    translated = Coupon.label_prefix
    interpolated = Coupon.new.label
    raise "Unexpected translation conformance" unless fallback == "Coupon" &&
      translated == ["alternate", "copy"] && interpolated == "#{translated} "
    { fallback: fallback.class.name, translated: translated.class.name, interpolated: interpolated.class.name }
  ensure
    I18n.backend = original
  end
end
methods = %i[append_features included class_methods].map do |name|
  source_location.call("activesupport", ActiveSupport::Concern.instance_method(name))
end
methods << source_location.call("activemodel", ActiveModel::Name.instance_method(:human))
methods << source_location.call("i18n", I18n::Backend::Simple.instance_method(:translate))
puts JSON.pretty_generate({ methods:, concerns:, rejected_email: failures,
  model_name_translation: model_name_translation })

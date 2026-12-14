# frozen_string_literal: true

# Trace a separate boot so the instrumentation cannot change the reference
# inventory. Only call known shop receivers, never execute arbitrary delegates.
ENV["DATABASE_URL"] = "sqlite3::memory:"
delegates = {}
callbacks = {}
trace = TracePoint.new(:call) do |event|
  case event.method_id
  when :generate
    next unless event.path.end_with?("/active_support/delegation.rb")
    get = event.binding.method(:local_variable_get)
    owner = get.call(:owner)
    target = get.call(:to)
    next unless %i[all scope].include?(target) && !get.call(:prefix) && !get.call(:as)
    location = get.call(:location)
    next unless location
    get.call(:methods).each do |name|
      delegates[[owner, name.to_s]] = [location.path, location.lineno, target]
    end
  when :define_callbacks
    next unless event.path.end_with?("/active_support/callbacks.rb")
    site = caller_locations(1, 1).first
    event.binding.local_variable_get(:names).each do |name|
      next if Hash === name
      callbacks[[event.self, name.to_s]] = [site.path, site.lineno]
    end
  end
end
trace.enable do
  require_relative "../../test/fixture/shop/config/environment"
  raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
  ActiveRecord::Schema.verbose = false
  load Rails.root.join("db/schema.rb")
  Rails.application.eager_load!
end

require "digest"
bytes = File.binread(ARGV.fetch(0))
data = JSON.parse(bytes)
raise unless data.fetch("lock") == Digest::SHA256.file(Rails.root.join("Gemfile.lock")).hexdigest
roots = Gem.loaded_specs.values.to_h { |spec| [spec.full_gem_path + "/", spec.name] }
def site(roots, file, line)
  return unless file && File.file?(file)
  root = roots.keys.find { file.start_with?(_1) }
  return unless root
  { gem: roots.fetch(root), path: file.delete_prefix(root), line:, sha256: Digest::SHA256.file(file).hexdigest }
end

def describe_method(roots, method)
  { owner: method.owner.name, original: method.original_name, parameters: method.parameters,
    site: site(roots, *method.source_location) }
end

proxy = Customer.create!(name: "Trace").orders
receivers = { ActiveRecord::Querying => [Order, :all], ActiveRecord::Associations::CollectionProxy => [proxy, :scope] }
pending = data.fetch("runtime_only") - data.fetch("guarded").fetch("rows").reject { _1["rejection"] }.map { _1.values_at("gem", "path", "owner", "singleton", "name") }
pending_keys = pending.to_h { [_1, true] }
rows = []
data.fetch("observed").each do |obs|
  key = obs.values_at("gem", "path", "owner", "singleton", "name")
  gem, path, owner, singleton, name = key
  next unless obs["active"] && pending_keys[key]
  next unless %w[lib/active_record/querying.rb lib/active_record/associations/collection_proxy.rb lib/active_support/callbacks.rb].include?(path)
  host = Object.const_get(owner)
  scope = singleton ? host.singleton_class : host
  next unless scope.public_method_defined?(name)
  method = scope.public_instance_method(name)
  next unless method && method.owner == scope
  file = File.join(Gem.loaded_specs.fetch(gem).full_gem_path, path)
  next unless method.source_location == [file, obs["line"]] && Digest::SHA256.file(file).hexdigest == obs["source_sha256"]
  next unless method.parameters.map { _1.compact.map(&:to_s) } == obs["parameters"]
  base = { key:, wrapper: describe_method(roots, method) }
  if receivers.key?(scope)
    obj, target = receivers.fetch(scope)
    next unless delegates[[scope, name]] == [file, obs["line"], target]
    actual = obj.public_method(name)
    row = base.merge(kind: "delegate", via: target, receiver: obj.equal?(Order) ? "Order" : "Customer#orders")
    if actual.owner != scope || actual.source_location != method.source_location
      row[:override] = describe_method(roots, actual)
    else
      relation = obj.public_send(target)
      if relation.class.public_method_defined?(name)
        implementation = relation.public_method(name)
        row[:target] = describe_method(roots, implementation)
      else
        row[:missing] = true
      end
    end
    rows << row
  elsif path == "lib/active_support/callbacks.rb"
    match = /\A_run_(.+)_callbacks!?\z/.match(name) || /\A_(.+)_callbacks=?\z/.match(name)
    next unless match
    event = match[1]
    origin = (singleton ? [host] : scope.ancestors).find { callbacks.key?([_1, event]) }
    next unless origin
    rows << base.merge(kind: "callback", event:, defined_on: origin.name, macro: site(roots, *callbacks.fetch([origin, event])),
                       aliased: method.original_name.to_s != name)
  end
end

# Exercise only side-effect-free calls on this fixture. A body-level
# precondition can still reject an arity admitted by both parameter lists.
conformances = []
receivers.each_value do |obj, via|
  relation = obj.public_send(via)
  raise unless obj.limit(1).limit_value == 1 && obj.offset(2).offset_value == 2
  { limit: [], offset: [], none: [1], first: [1, 2], reorder: [] }.each do |name, args|
    next unless rows.any? { _1[:via] == via && _1[:target] && _1[:key].last == name.to_s }
    errors = [obj, relation].map do |receiver|
      begin
        receiver.public_send(name, *args)
        raise "Unexpected success for #{name}"
      rescue ArgumentError => error
        error.message
      end
    end
    raise unless errors.uniq.one?
    conformances << { via:, name:, count: args.size, error: errors.first }
  end
end

probe = Class.new do
  include ActiveSupport::Callbacks
  define_callbacks :work
end
object = probe.new
raise unless object._run_work_callbacks { :ok } == :ok && object._run_work_callbacks.nil?
before = object.method(:_run_work_callbacks)
probe.set_callback(:work, :before) { throw :abort }
after = object.method(:_run_work_callbacks)
raise unless before.original_name != after.original_name && object._run_work_callbacks { raise "unexpected yield" } == false

puts JSON.generate({ runtime_sha256: Digest::SHA256.hexdigest(bytes), pending: pending.size, rows:, conformances:,
                     abort_conformance: [before, after].map { describe_method(roots, _1) } })

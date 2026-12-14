# frozen_string_literal: true

# Boot just the shop. Compare active definitions with the source snapshot
# before invoking the constructors and checking the readers on real objects.
ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require_relative "constructors"
require "json"

Rails.application.eager_load!

def conformance(item)
  name = item.fetch(:owner)
  klass = Object.const_get(name, false)
  raise "unexpected constructor" unless klass.method(:new).owner == Class && klass.superclass == Object
  reader = item.fetch(:reader)
  init = klass.instance_method(:initialize)
  accessor = klass.public_instance_method(reader)
  path = Rails.root.join(item.fetch(:path)).to_s
  raise "source changed" unless Digest::SHA256.file(path).hexdigest == item[:sha256]
  raise "constructor changed" unless init.owner == klass && init.source_location == [path, item[:constructor]]
  raise "reader changed" unless accessor.owner == klass && accessor.source_location == [path, item[:at]]
  raise "unexpected reader parameters" unless accessor.parameters.empty?
  raise "writer available" if klass.method_defined?("#{reader}=") || klass.private_method_defined?("#{reader}=")

  positionals = item.fetch(:positionals)
  parameters = positionals.map { [:req, _1.to_sym] }
  parameters.last[0] = :opt if item[:default]
  parameters.concat(item[:keywords].map { [:key, _1.to_sym] })
  raise "parameters changed" unless init.parameters == parameters
  subclasses = klass.descendants
  subclasses.each do |sub|
    raise "overridden reader" unless sub.public_instance_method(reader).owner == klass
  end

  keywords = item[:keywords].to_h { [_1.to_sym, true] }
  args = Array.new(positionals.size) { Object.new }
  values = [nil, false, 42, +"word", Object.new]
  values.each do |value|
    args[item[:slot]] = value
    object = klass.new(*args, **keywords)
    raise "value changed" unless object.public_send(reader).equal?(value)
  end
  if item[:default]
    raise "unexpected default" unless klass.new(*args.take(args.size - 1)).public_send(reader) == item[:default]
  end

  # An external write and a replaced reader separately break the claim.
  original = klass.new(*args)
  original.instance_variable_set(:"@#{reader}", :changed)
  raise unless original.public_send(reader) == :changed
  other = klass.new(*args)
  other.define_singleton_method(reader) { :replaced }
  raise unless other.public_send(reader) == :replaced
  item.merge(subclasses: subclasses.map(&:name).sort, identity_checks: values.size,
             default_checked: !item[:default].nil?, counterexamples: %w[external_write singleton_override])
end

files = Rails.root.glob("app/**/*.rb").to_h { |path| [path.relative_path_from(Rails.root).to_s, path.binread] }
report = Constructors.scan(files)
verified = report[:candidates].filter_map do |item|
  begin
    conformance(item)
  rescue StandardError => error
    report[:rejected] << item.slice(:owner, :path).merge(reason: error.message)
    nil
  end
end
dir = ARGV.fetch(0)
Dir.mkdir(dir)
File.write(File.join(dir, "constructors.json"), JSON.pretty_generate({ verified:, rejected: report[:rejected] }))
File.write(File.join(dir, "constructors.rbs"), verified.map { Constructors.signature(_1) }.join("\n"))
abort "Review changed constructor coverage" unless verified.map { _1[:owner] }.sort == %w[Money ShippingQuote TypedId]
puts "Verified #{verified.size} constructor-reader pairs in the shop."

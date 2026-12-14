# frozen_string_literal: true

# Load the gems the plan names and record the constants the application
# references that those gems define. A constant Ruby itself defines is
# skipped. Mocha's methods are recorded only from Mocha's own files, so
# Object and Class are not given the rest of their methods.
require "bundler/setup"
require "digest"
require "json"

plan = JSON.parse(File.binread(ARGV.fetch(0)))
if plan["unresolved"]
  puts JSON.pretty_generate(plan)
  exit
end

loaded = {}
PortableRequires = {
  "i18n" => "i18n", "ostruct" => "ostruct", "vcr" => "vcr", "git_hub_bub" => "git_hub_bub",
  "warden" => "warden", "devise" => "devise", "omniauth" => "omniauth", "yard" => "yard",
  "sentry-ruby" => "sentry-ruby", "prawn" => "prawn", "scout_apm" => "scout_apm",
  "wicked" => "wicked", "capybara" => "capybara", "rack-mini-profiler" => "rack-mini-profiler",
  "activerecord" => "active_record", "parslet" => "parslet", "svg-graph" => "SVG/Graph/TimeSeries"
}
plan.fetch("versions").each_key do |gem_name|
  next unless PortableRequires.key?(gem_name)
  require_path = PortableRequires.fetch(gem_name)
  spec = Gem.loaded_specs[gem_name]
  next unless spec
  begin
    require require_path
  rescue LoadError
    next
  end
  loaded[gem_name] = spec.version.to_s
  unless loaded[gem_name] == plan.fetch("versions").fetch(gem_name)
    puts JSON.pretty_generate(unresolved: "loaded #{gem_name} #{loaded[gem_name]} is not the locked version")
    exit
  end
end

names = ->(list) { list.map(&:to_s).uniq.grep(/\A[A-Za-z_]\w*[?!=]?\z/).sort }
constants = {}
plan.fetch("names").each do |name|
  value = begin
    Object.const_get(name)
  rescue NameError, LoadError
    next
  end
  next unless value.is_a?(Module) && value.name == name
  location = Object.const_source_location(name)
  next if location.nil? || location.empty? || location.first.nil?
  spec = Gem.loaded_specs.values.find { |item| location.first.start_with?(item.full_gem_path + "/") }
  next unless spec && plan.fetch("versions").key?(spec.name)
  constants[name] = {
    kind: value.is_a?(Class) ? "class" : "module", gem: spec.name, version: spec.version.to_s,
    # A protected method answers an implicit call from a subclass and a call
    # on another instance of it, so it is listed with the public ones; a
    # private one answers only the implicit call.
    instance: names.(value.public_instance_methods + value.protected_instance_methods - Object.public_instance_methods),
    private_instance: names.(value.private_instance_methods - Object.private_instance_methods),
    singleton: names.(value.singleton_class.public_instance_methods - Module.public_instance_methods)
  }
end

patches = {}
if plan.fetch("mocha")
  require "minitest"
  require "mocha/minitest"
  spec = Gem.loaded_specs.fetch("mocha")
  unless spec.version.to_s == plan.dig("versions", "mocha")
    puts JSON.pretty_generate(unresolved: "loaded mocha is not the locked version")
    exit
  end
  from_gem = lambda do |mod|
    mod.public_instance_methods(true).filter_map do |name|
      method = mod.instance_method(name)
      file = method.source_location&.first
      name.to_s if file&.start_with?(spec.full_gem_path + "/") && name.to_s.match?(/\A[A-Za-z_]\w*[?!=]?\z/)
    rescue NameError
      nil
    end.uniq.sort
  end
  object_methods = from_gem.(Object)
  # `stub` is the name tests call. Mocha defines `stubs` and answers `stub`
  # from the same file; keep the name the tests spell when it is Mocha's.
  if Object.respond_to?(:stub) || Object.instance_methods.include?(:stub)
    file = (Object.instance_method(:stub).source_location rescue nil)&.first
    object_methods << "stub" if file&.start_with?(spec.full_gem_path + "/")
  end
  patches["Object"] = { "instance" => object_methods.uniq.sort, "gem" => "mocha" }
  patches["Class"] = { "instance" => from_gem.(Class), "gem" => "mocha" }
  loaded["mocha"] = spec.version.to_s
end
if plan["minitest_mock"]
  require "minitest"
  require "minitest/mock"
  spec = Gem.loaded_specs.fetch("minitest-mock")
  unless spec.version.to_s == plan.dig("versions", "minitest-mock")
    puts JSON.pretty_generate(unresolved: "loaded minitest-mock is not the locked version")
    exit
  end
  added = Object.public_instance_methods(true).filter_map do |name|
    file = Object.instance_method(name).source_location&.first
    name.to_s if file&.start_with?(spec.full_gem_path + "/") && name.to_s.match?(/\A[A-Za-z_]\w*[?!=]?\z/)
  rescue NameError
    nil
  end
  current = patches.dig("Object", "instance") || []
  patches["Object"] = { "instance" => (current + added).uniq.sort, "gem" => "minitest-mock" }
  loaded["minitest-mock"] = spec.version.to_s
end

puts JSON.pretty_generate(plan.merge("loaded" => loaded, "constants" => constants, "patches" => patches))

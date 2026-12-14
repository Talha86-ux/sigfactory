# frozen_string_literal: true

# Lists the public methods of the Nokogiri node set that assert_select
# returns, and of Nokogiri itself, in the locked Nokogiri. The integration
# contract declares those classes with only the methods it types, so every
# other method is declared untyped instead of refused.

require "json"

lock = File.read(ARGV.fetch(0))
version = lock[/^    nokogiri \(([^)-]+)/, 1]
require "nokogiri"
loaded = Gem.loaded_specs["nokogiri"]
unless version && loaded && loaded.version.to_s == version
  puts JSON.pretty_generate(unresolved: "Nokogiri conformance version mismatch")
  exit
end
names = ->(list) { list.map(&:to_s).uniq.sort }
puts JSON.pretty_generate(
  version:,
  node_set: names.(Nokogiri::XML::NodeSet.public_instance_methods - Object.public_instance_methods),
  nokogiri: names.(Nokogiri.singleton_class.public_instance_methods - Module.public_instance_methods)
)

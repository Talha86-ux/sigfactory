# frozen_string_literal: true

require "digest"
require "json"

plan = JSON.parse(File.read(ARGV.fetch(0)))
if plan["unresolved"]
  puts JSON.pretty_generate(plan)
  exit
end

require "rails"
before_boot = Rails.application.nil?
require_relative "../../test/fixture/shop/config/environment"
app = Rails.application
after_boot = Rails.initialized? && app.instance_of?(Shop::Application) && Rails.application.equal?(app)
routes = app.routes
route_helpers = routes.url_helpers
option = :sigfactory_application_conformance_option
app.config.public_send(:"#{option}=", "marker")
matched = plan.fetch("sources").all? do |path, row|
  gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
  gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
end
unless matched
  puts JSON.pretty_generate(unresolved: "Rails application conformance source mismatch")
  exit
end

observations = { before_boot:, after_boot:,
  route_module: routes.is_a?(ActionDispatch::Routing::RouteSet) && route_helpers.instance_of?(Module),
  dynamic_option: app.config.public_send(option) == "marker" }
raise "Unexpected Rails application behavior" unless observations.values.all?
reserved_config = app.config.class.instance_methods(true).map(&:to_s).uniq.sort
# The surface declares Rails, the application, its route set, and the URL
# helper module as closed types. Every other public method they answer is
# listed so the surface can declare it untyped instead of refusing it.
named = routes.named_routes.helper_names.map(&:to_s)
library_methods = {
  rails: Rails.singleton_class.public_instance_methods - Module.public_instance_methods,
  application: app.public_methods - Object.public_instance_methods,
  routes: routes.public_methods - Object.public_instance_methods,
  url_helpers: route_helpers.public_methods - Module.public_instance_methods
}.transform_values { |names| (names.map(&:to_s) - named).uniq.sort }
puts JSON.pretty_generate(plan.merge(observations, reserved_config:, library_methods:))

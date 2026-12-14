# frozen_string_literal: true

# Observes the application object of the booted application: that Rails
# has none before an application class registers itself, that the booted
# one is the instance of that class and stays the one Rails answers, that
# its route set gives a module of URL helpers, and that a configuration
# option set at run time reads back. It hands the contract the names that
# the configuration reserves and the public methods of Rails, the
# application, the route set, and the helper module, which the contract
# declares untyped. The form boots the application and holds the loaded
# files to the plan's digests before this runs.

require_relative "../../../conformance"

Contracts::Conformance.run("application_surface", plan: :required) do |check|
  app = Rails.application
  # The form booted the application first, so the state before boot is
  # made again for one call: no registered class and no cached instance.
  check.holds("Rails has no application before a class registers one") do
    cached = Rails.application
    registered = Rails.app_class
    begin
      Rails.application = nil
      Rails.app_class = nil
      check.observing { Rails.application }.nil?
    ensure
      Rails.app_class = registered
      Rails.application = cached
    end
  end
  check.holds("the booted application is the one instance of the registered class") do
    Rails.initialized? && app.instance_of?(Rails.app_class) && check.observing { Rails.application }.equal?(app)
  end
  routes = check.observing { app.routes }
  route_helpers = check.observing { routes.url_helpers }
  check.holds("the route set gives a module of URL helpers") do
    routes.is_a?(ActionDispatch::Routing::RouteSet) && route_helpers.instance_of?(Module)
  end
  check.holds("a configuration option set at run time reads back") do
    option = :sigfactory_application_conformance_option
    check.observing do
      app.config.public_send(:"#{option}=", "marker")
      app.config.public_send(option) == "marker"
    end
  end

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
  check.saw(reserved_config:, library_methods:)
end

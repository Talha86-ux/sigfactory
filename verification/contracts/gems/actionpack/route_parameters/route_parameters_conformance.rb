# frozen_string_literal: true

# Runs requests through a made-up route set to see that a required path
# segment reaches params as a String over a query key and a body key of
# the same name, and that an optional segment left out reads nil. Then it
# reads the routes of the application of the run, and of each engine it
# mounts, and the controllers they dispatch to: the classes and modules
# of the application among each one's ancestors, the methods of the
# application that a library ancestor also defines, which the library may
# call by name, and the key params wrapping writes. It reads and writes no
# database.

require "json"
require_relative "../../../conformance"

module RouteParametersConformance
  # A made-up controller that answers what it reads, made once the
  # application is booted.
  def self.made_controller
    const_set(:ParcelsController, Class.new(ActionController::Base) do
      skip_forgery_protection
      wrap_parameters :parcel, format: [:json]

      def show
        render plain: JSON.generate([params[:id].class.name, params[:id], params[:part]])
      end
    end)
  end

  def self.answer(routes, method, path, **options)
    env = Rack::MockRequest.env_for(path, method:, **options)
    _, _, body = routes.call(env)
    text = +""
    body.each { text << _1 }
    body.close if body.respond_to?(:close)
    JSON.parse(text)
  end

  def self.inside?(path)
    path&.start_with?("#{Rails.root}/app/")
  end

  def self.own?(mod)
    name = mod.name
    name && inside?(Object.const_source_location(name)&.first)
  rescue NameError
    false
  end

  # Each route that dispatches to a controller, in this route set and in
  # the route set of each engine it mounts, and how many run a block or a
  # Rack application that may run one.
  def self.routes(set, seen = [])
    found = { routes: [], dynamic: false, blocks: 0, unresolved: [] }
    set.routes.each do |route|
      app = route.app
      inner = app.respond_to?(:app) ? app.app : app
      if route.dispatcher?
        defaults = route.defaults
        names = route.path.names
        found[:dynamic] ||= names.include?("controller") || names.include?("action")
        controller = defaults[:controller]
        action = defaults[:action]
        next found[:dynamic] = true unless controller && action
        klass = "#{controller.camelize}Controller".safe_constantize
        next found[:unresolved] << controller unless klass.is_a?(Class)
        found[:routes] << { class: klass.name, action: action.to_s, required: route.required_parts.map(&:to_s).sort }
      elsif inner.is_a?(Class) && inner < Rails::Engine || inner.is_a?(Rails::Engine)
        engine = inner.is_a?(Class) ? inner.instance : inner
        next if seen.include?(engine)
        nested = routes(engine.routes, [*seen, engine])
        found[:routes].concat(nested[:routes])
        found[:dynamic] ||= nested[:dynamic]
        found[:blocks] += nested[:blocks]
        found[:unresolved].concat(nested[:unresolved])
      elsif inner.is_a?(ActionDispatch::Routing::Redirect)
        next
      elsif inner.is_a?(Proc) || inner.is_a?(Method) || (inner.is_a?(Class) && inner < ActionController::Metal)
        found[:blocks] += 1
      end
      # Any other Rack application, such as a dashboard of a job queue,
      # runs no controller of the application.
    end
    found
  end

  def self.dispatched(names)
    names.uniq.sort.to_h do |name|
      klass = Object.const_get(name)
      ancestors = klass.ancestors.select { _1.is_a?(Class) && own?(_1) }.map(&:name)
      modules = klass.ancestors.select { !_1.is_a?(Class) && own?(_1) }.map(&:name).sort
      options = klass.respond_to?(:_wrapper_options) ? klass._wrapper_options : nil
      wrapper = options && options.format.any? ? options.name&.to_s : nil
      [name, { ancestors:, modules:, wrapper: }]
    end
  end

  # The methods each class of the application defines that a library
  # ancestor of it defines too: a library may call one by its name.
  def self.hooks(classes)
    classes.uniq.sort.to_h do |name|
      klass = Object.const_get(name)
      defined = klass.instance_methods(false) + klass.private_instance_methods(false)
      library = klass.ancestors.drop(1).reject { own?(_1) }
      [name, defined.select { |method| library.any? { _1.method_defined?(method, false) || _1.private_method_defined?(method, false) } }
        .map(&:to_s).sort]
    end
  end
end

Contracts::Conformance.run("route_parameters", plan: :required) do |check|
  RouteParametersConformance.made_controller
  made = ActionDispatch::Routing::RouteSet.new
  made.draw do
    get "parcels/:id(/:part)" => "route_parameters_conformance/parcels#show"
    post "parcels/:id(/:part)" => "route_parameters_conformance/parcels#show"
  end
  check.holds("a required segment reaches params as a String over a query key") do
    RouteParametersConformance.answer(made, "GET", "/parcels/7?id=9&part=x") == ["String", "7", "x"]
  end
  check.holds("a required segment wins over a form body key and a query key") do
    RouteParametersConformance.answer(made, "POST", "/parcels/7/a?id=9", params: { id: "8", part: "b" }) == ["String", "7", "a"]
  end
  # Whether the body's other keys reach params depends on the parsers the
  # application sets, so only the segment is held here.
  check.holds("a required segment wins over a JSON body key, also where params wrapping runs") do
    RouteParametersConformance.answer(made, "POST", "/parcels/7", input: JSON.generate(id: 8, part: 1),
      "CONTENT_TYPE" => "application/json").first(2) == ["String", "7"]
  end
  check.holds("an escaped segment reads as a String") do
    RouteParametersConformance.answer(made, "GET", "/parcels/a%2Fb") == ["String", "a/b", nil]
  end
  check.holds("an optional segment left out reads nil") do
    RouteParametersConformance.answer(made, "GET", "/parcels/7").last.nil?
  end

  # Rails 8 draws the routes of an application that loads lazily, as the
  # test environment does, at the first request: draw them now.
  Rails.application.reload_routes_unless_loaded if Rails.application.respond_to?(:reload_routes_unless_loaded)
  found = RouteParametersConformance.routes(Rails.application.routes)
  classes = found[:routes].map { _1[:class] }
  dispatched = RouteParametersConformance.dispatched(classes)
  owners = dispatched.values.flat_map { _1[:ancestors] }
  check.saw(routes: found[:routes].uniq.sort_by { [_1[:class], _1[:action], _1[:required]] }, dynamic: found[:dynamic],
    blocks: found[:blocks], unresolved: found[:unresolved].uniq.sort, classes: dispatched,
    hooks: RouteParametersConformance.hooks(owners))
end

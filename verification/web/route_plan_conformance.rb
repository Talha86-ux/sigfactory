# frozen_string_literal: true

require "digest"
require "json"
require "uri"
# The conformance boots the shop by default. SIGFACTORY_ROUTE_APP names a copy of the
# target, in the test environment, for a draw block that needs the app's own
# gems and models, such as Devise's devise_for, where the shop cannot boot on
# the target's gems.
if ENV["SIGFACTORY_ROUTE_APP"]
  ENV["RAILS_ENV"] = "test"
  require File.join(ENV.fetch("SIGFACTORY_ROUTE_APP"), "config/environment")
else
  require_relative "../../test/fixture/shop/config/environment"
end
require "action_controller"

module RoutePlanConformance
  PathParameter = Struct.new(:to_param)

  def self.rejects?(helpers, method, arguments)
    helpers.public_send(method, *arguments)
    false
  rescue ActionController::UrlGenerationError
    true
  end

  def self.apply(mapper, row)
    case row.fetch("operation")
    when "root" then mapper.root(row.fetch("target"))
    when "get" then mapper.get(row.fetch("path"), to: row.fetch("target"), as: row.fetch("name").to_sym)
    when "resources", "resource"
      name = row.fetch("name").to_sym
      options = row.fetch("options").transform_keys(&:to_sym)
      options[:only] = options.fetch(:only).map(&:to_sym)
      nested = row.fetch("nested")
      if nested.empty?
        mapper.public_send(row.fetch("operation"), name, **options)
      else
        mapper.public_send(row.fetch("operation"), name, **options) do
          nested.each { RoutePlanConformance.apply(mapper, _1) }
        end
      end
    when "member"
      mapper.member { row.fetch("nested").each { RoutePlanConformance.apply(mapper, _1) } }
    when "post"
      mapper.post(row.fetch("name").to_sym)
    else
      raise "Unexpected route operation"
    end
  end

  def self.observe_helper(helpers, method, required, format_segment)
    ids = required.each_index.map { "marker-#{_1}" }
    path = helpers.public_send(method, *ids)
    raise "Invalid route result" unless path.is_a?(String) && path.start_with?("/") && ids.all? { path.include?(_1) }

    keywords = required.zip(ids).to_h
    if required.any?
      object_path = helpers.public_send(method, *ids.map { PathParameter.new(_1) })
      raise "Object parameter changed the path" unless object_path == path
      raise "Missing route arguments were accepted" unless rejects?(helpers, method, [])
      raise "Nil route parameter was accepted" unless rejects?(helpers, method, [PathParameter.new(nil), *ids.drop(1)])
      raise "Missing route keywords were accepted" unless rejects?(helpers, method, [{ format: :json }])
      raise "Keyword path parameters changed the path" unless helpers.public_send(method, **keywords) == path
    end
    with_format = format_segment ? "#{path}.json" : "#{path}?format=json"
    with_positional_format = format_segment ? "#{path}.json" : path
    calls = [
      [[*ids, "json"], with_positional_format],
      [[*ids, :json], with_positional_format],
      [[*ids, nil], path],
      [[*ids, { format: :json }], with_format],
      [[*ids, { format: nil }], path],
      [[*ids, { anchor: "note" }], "#{path}#note"],
      [[keywords.merge(format: :json, anchor: "note")], "#{with_format}#note"]
    ]
    calls.each do |arguments, expected|
      raise "Changed route format or option behavior" unless helpers.public_send(method, *arguments) == expected
    end
    { name: method, required:, format_segment:, path:, parameter_probes: required.any?, option_probes: calls.size }
  end

  def self.query_matches?(helpers, method, positional, keyword, path, query)
    uri = URI.parse(helpers.public_send(method, *positional, **keyword))
    return false unless uri.path == path && !uri.host && !uri.scheme
    URI.decode_www_form(uri.query.to_s).sort == query.sort && uri.fragment == keyword[:anchor]
  rescue URI::InvalidURIError, ActionController::UrlGenerationError, ArgumentError
    false
  end

  def self.query_options(helpers, row, keys)
    return { query_keys: [], unresolved_query_keys: {} } if keys.empty?
    method = row.fetch(:name)
    required = row.fetch(:required)
    ids = required.each_index.map { "marker-#{_1}" }
    path = row.fetch(:path)
    unresolved = {}
    approved = keys.sort.select do |key|
      symbol = key.to_sym
      if required.include?(symbol)
        unresolved[key] = "required path key"
      elsif ActionDispatch::Routing::RouteSet::RESERVED_OPTIONS.include?(symbol)
        unresolved[key] = "reserved Rails option"
      elsif ["query &/?= + é", ""].all? { query_matches?(helpers, method, ids, { symbol => _1 }, path, [[key, _1]]) }
        next true
      else
        unresolved[key] = "not reproduced as a query key"
      end
      false
    end
    values = approved.to_h { |key| [key, "marker + #{key}"] }
    keywords = values.transform_keys(&:to_sym)
    with_format = row.fetch(:format_segment) ? "#{path}.json" : path
    format_query = row.fetch(:format_segment) ? {} : { "format" => "json" }
    options = keywords.merge(format: :json, anchor: "note")
    if approved.any? && !(query_matches?(helpers, method, ids, options, with_format, values.merge(format_query).to_a) &&
        query_matches?(helpers, method, [], required.zip(ids).to_h.merge(options), with_format, values.merge(format_query).to_a))
      approved.each { unresolved[_1] = "combined options were not reproduced" }
      approved = []
    end
    { query_keys: approved, unresolved_query_keys: unresolved }
  end

  def self.observe(plan)
    gem = Gem.loaded_specs.fetch("actionpack")
    return { unresolved: "Action Pack version differs from target lock" } unless plan.fetch("gem") == gem.full_name
    plan.fetch("evidence").each do |path, row|
      bytes = File.binread(File.join(gem.full_gem_path, path))
      raise "Changed Action Pack source" unless Digest::SHA256.hexdigest(bytes) == row.fetch("sha256")
    end
    body = plan["body"]
    rows = plan.fetch("rows")
    irregular = rows&.any? do |row|
      row.fetch("operation") == "resources" && row.fetch("name").singularize != row.fetch("name").delete_suffix("s")
    end
    return { unresolved: "resource name uses an irregular singular" } if irregular

    routes = ActionDispatch::Routing::RouteSet.new
    if rows
      routes.draw do
        mapper = self
        rows.each { RoutePlanConformance.apply(mapper, _1) }
      end
    else
      if (app = ENV["SIGFACTORY_ROUTE_APP"])
        bytes = File.binread(File.join(app, "config/routes.rb"))
        return { unresolved: "booted routes differ from the plan" } unless Digest::SHA256.hexdigest(bytes) == plan.fetch("digest")
      end
      if (name = body["application"]) && Rails.application.class.name != name
        return { unresolved: "routes drawn on another application" }
      end
      body.fetch("requires", []).each { require _1 }
      # The app's own draw block, run in a fresh route set: the helpers come
      # from Rails itself, not from rules that derive them.
      # A draw block that names the app's own constants, such as a model's
      # format in a constraint, needs the booted app.
      begin
        routes.draw { instance_eval(body.fetch("text"), "config/routes.rb", body.fetch("line")) }
      rescue NameError => e
        raise if e.is_a?(NoMethodError) || ENV["SIGFACTORY_ROUTE_APP"]
        return { unresolved: "the draw block names #{e.name}, which needs the booted app" }
      end
    end
    helpers = routes.url_helpers
    included = Class.new { include helpers }.new
    candidates = plan.fetch("query_candidates").group_by { _1.fetch("helper") }
    unresolved = {}
    paths = routes.named_routes.sort_by { |name, _| name }.filter_map do |name, route|
      method = "#{name}_path"
      # A segment constraint rejects the probe values, and the model has no
      # constraints, so such a helper stays untyped with its reason.
      if (route.requirements.keys - %i[controller action]).any?
        unresolved[method] = "path segment constraint"
        next
      end
      row = observe_helper(helpers, method, route.required_parts, route.segment_keys.include?(:format))
      keys = candidates.fetch(method, []).map { _1.fetch("key") }.uniq
      result = row.merge(query_options(helpers, row, keys))
      result.merge(included: included_helper?(included, result, keys))
    end
    # A direct route is a block the app writes, outside the model.
    routes.named_routes.helper_names.each do |helper|
      name = helper.to_s
      next unless name.end_with?("_path") && !routes.named_routes.key?(name.delete_suffix("_path"))
      unresolved[name] = "direct route"
    end
    result = plan.merge("paths" => paths)
    rows ? result : result.merge("unresolved_helpers" => unresolved.sort.to_h)
  end

  def self.included_helper?(included, expected, keys)
    named = expected.fetch(:name)
    observed = observe_helper(included, named, expected.fetch(:required), expected.fetch(:format_segment))
    observed.merge(query_options(included, observed, keys)) == expected
  rescue RuntimeError, ArgumentError, NoMethodError, ActionController::UrlGenerationError
    false
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(plan["unresolved"] ? plan : RoutePlanConformance.observe(plan))
end

# frozen_string_literal: true

require_relative "../queries/model_query_certificates"
require_relative "portable_routes"

module ApplicationCertificates
  def self.method_types(declarations, owner, name, kind = :instance)
    members = ModelQueryCertificates.members(declarations, owner)
    ModelQueryCertificates.definition(members, name, kind).map(&:to_s)
  end

  def self.render(report, signature, files = {})
    proof = ["import ApplicationSurface", "open Sigfactory.ApplicationSurface"]
    return proof if report["unresolved"]
    observed = report.fetch("observation")
    flags = %w[before_boot after_boot route_module dynamic_option]
    raise "Changed Rails application conformance" unless observed.slice(*flags) == flags.to_h { [_1, true] }
    sources = report.fetch("config_hashes")
    raise "Missing Rails boot sources" unless sources.keys.sort == %w[config/application.rb config/environment.rb]
    declarations = RBS::Parser.parse_signature(signature).last
    # The application object may carry methods the app defines on it in
    # class << Rails.application, which the signature adds as an interface.
    results = ["() -> ::Rails::Application", "() -> (::Rails::Application & ::Rails::_ApplicationObject)"]
    unless results.include?(method_types(declarations, "::Rails", :application, :singleton).join)
      raise "Changed boot-context application result"
    end
    paths = report.fetch("paths")
    if paths.any?
      routes = method_types(declarations, "::Rails::Application", :routes)
      helpers = method_types(declarations, "::Rails::_ApplicationRoutes", :url_helpers)
      expected = RBS::Parser.parse_method_type("() -> (::Module & ::Rails::_ApplicationUrlHelpers)").to_s
      raise "Changed application route surface" unless routes == ["() -> ::Rails::_ApplicationRoutes"] && helpers == [expected]
      paths.each do |path|
        actual = method_types(declarations, "::Rails::_ApplicationUrlHelpers", path.fetch("name").to_sym)
        expected = PortableRoutes.overloads(path).map { RBS::Parser.parse_method_type(_1).to_s }
        raise "Changed application helper overloads" unless actual == expected
      end
    end
    options = report.fetch("options")
    if options.any? && method_types(declarations, "::Rails::Application", :config) != ["() -> ::Rails::_ApplicationConfig"]
      raise "Changed application config surface"
    end
    options.each do |option|
      actual = method_types(declarations, "::Rails::_ApplicationConfig", option.fetch("name").to_sym)
      raise "Changed application config reader" unless actual == ["() -> #{option.fetch('type')}"]
    end
    helpers = paths.to_h { [_1.fetch("name"), _1] }
    report.fetch("included_routes", []).each do |row|
      raise "Different route inclusion source" unless files.fetch(row.fetch("path")) == row.fetch("source_sha256")
      row.fetch("methods").each do |name|
        helper = helpers.fetch(name)
        raise "Unchecked route inclusion" unless helper.fetch("included")
        actual = method_types(declarations, "::#{row.fetch('owner')}", name.to_sym)
        expected = PortableRoutes.overloads(helper).map { RBS::Parser.parse_method_type(_1).to_s }
        raise "Changed included route helper overloads" unless actual == expected
      end
      if row["constructor"] && method_types(declarations, "::#{row.fetch('owner')}", :initialize) != ["(top) -> void"]
        raise "Changed route-owner constructor shape"
      end
    end
    option_types = options.to_h { [_1.fetch("name"), _1.fetch("type")] }
    report.fetch("forwarders", []).each do |row|
      raise "Different Rails wrapper source" unless files.fetch(row.fetch("path")) == row.fetch("source_sha256")
      target = row.fetch("target")
      type = case row.fetch("kind")
      when "config"
        "() -> #{option_types.fetch(target)}"
      when "route"
        raise "Different Rails wrapper arity" unless helpers.fetch(target).fetch("required").one?
        "(#{PortableRoutes::PATH_ARGUMENT}) -> ::String"
      else
        raise "Unsupported Rails wrapper"
      end
      expected = RBS::Parser.parse_method_type(type).to_s
      actual = method_types(declarations, "::#{row.fetch('owner')}", row.fetch("name").to_sym, :singleton)
      raise "Changed Rails wrapper type" unless row.fetch("type") == type && actual == [expected]
    end
    proof + [
      "theorem rails_before_boot : application none none = none := preboot_has_no_application",
      "theorem rails_after_registration (name : String) : application none (some name) = some name := registered_application_present name",
      "theorem included_path_available (helper : String) : routeMethod none (some helper) = some helper := included_helper_available helper",
      "theorem constructor_stores_input (storage : String → Option String) (slot input : String) : assign storage slot input slot = some input := assignment_stores_argument storage slot input",
      "theorem wrapper_preserves_result (lookup : String → Option (String → String)) (target : String) (call : String → String) (input : String) (h : lookup target = some call) : forward lookup target input = some (call input) := forwarding_preserves_result lookup target call input h"
    ]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  portable = JSON.parse(File.read(File.join(output, "portable.json")))
  report = portable.fetch("application_surface")
  signature = File.read(File.join(output, "application_surface.rbs"))
  File.write(File.join(output, "ApplicationSurfaceChecks.lean"),
    ApplicationCertificates.render(report, signature, portable.fetch("files")).join("\n") + "\n")
end

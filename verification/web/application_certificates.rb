# frozen_string_literal: true

# Writes the certificate of the application surface contract for one run: a
# Lean file that hands the checker of `ApplicationSurface.lean` the conformance
# flags and expected method specs from the report alongside the method
# signatures decoded from the written RBS. Lean decides whether the written RBS
# matches; this file only decodes the two sides and checks file digests around
# them.

require_relative "../queries/model_query_certificates"
require_relative "portable_routes"

module ApplicationCertificates
  def self.method_types(declarations, owner, name, kind = :instance)
    members = ModelQueryCertificates.members(declarations, owner)
    ModelQueryCertificates.definition(members, name, kind).map(&:to_s)
  rescue StandardError
    []
  end

  def self.single_type(declarations, owner, name, kind = :instance)
    types = method_types(declarations, owner, name, kind)
    types.one? ? types.first : nil
  end

  def self.lean_string(value)
    raise "Not a plain name: #{value.inspect}" unless value.is_a?(String) && value.match?(/\A[ -~]*\z/) && !value.match?(/["\\]/)
    "\"#{value}\""
  end

  def self.lean_option(value)
    value.nil? ? "none" : "(some #{lean_string(value)})"
  end

  def self.lean_bool(value)
    value ? "true" : "false"
  end

  def self.lean_method(owner, singleton, name, overloads)
    "{ owner := #{lean_string(owner)}, singleton := #{lean_bool(singleton)}, " \
      "name := #{lean_string(name)}, overloads := [#{overloads.map { lean_string(_1) }.join(', ')}] }"
  end

  def self.render(report, signature, files = {})
    proof = ["import ApplicationSurface", "open Sigfactory.ApplicationSurface"]
    return proof if report["unresolved"]
    observed = report.fetch("observation")
    # The boot files and source digests around the types, which no Lean theorem
    # speaks of: they bind the report to the checked files on disk.
    sources = report.fetch("config_hashes")
    raise "Missing Rails boot sources" unless sources.keys.sort == %w[config/application.rb config/environment.rb]

    declarations = RBS::Parser.parse_signature(signature).last
    paths = report.fetch("paths")
    options = report.fetch("options")
    helpers = paths.to_h { [_1.fetch("name"), _1] }
    option_types = options.to_h { [_1.fetch("name"), _1.fetch("type")] }

    expected_methods = []
    written_methods = []
    record = lambda do |owner, singleton, name, expected_overloads|
      kind = singleton ? :singleton : :instance
      expected_methods << lean_method(owner, singleton, name, expected_overloads)
      actual = method_types(declarations, owner, name.to_sym, kind)
      written_methods << lean_method(owner, singleton, name, actual) unless actual.empty?
    end

    paths.each do |path|
      name = path.fetch("name")
      overloads = PortableRoutes.overloads(path).map { RBS::Parser.parse_method_type(_1).to_s }
      record.call("::Rails::_ApplicationUrlHelpers", false, name, overloads)
    end

    options.each do |option|
      record.call("::Rails::_ApplicationConfig", false, option.fetch("name"), ["() -> #{option.fetch('type')}"])
    end

    report.fetch("included_routes", []).each do |row|
      raise "Different route inclusion source" unless files.fetch(row.fetch("path")) == row.fetch("source_sha256")
      owner = "::#{row.fetch('owner')}"
      row.fetch("methods").each do |name|
        helper = helpers.fetch(name)
        raise "Unchecked route inclusion" unless helper.fetch("included")
        overloads = PortableRoutes.overloads(helper).map { RBS::Parser.parse_method_type(_1).to_s }
        record.call(owner, false, name, overloads)
      end
      record.call(owner, false, "initialize", ["(top) -> void"]) if row["constructor"]
    end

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
      record.call("::#{row.fetch('owner')}", true, row.fetch("name"), [expected])
    end

    proof + [
      "-- Route helper RBS method types exceed Lean's default recursion depth when `decide` compares strings.",
      "set_option maxRecDepth 4096",
      "theorem emitted_application_surface :",
      "    accepts",
      "      { beforeBoot := #{lean_bool(observed['before_boot'] == true)},",
      "        afterBoot := #{lean_bool(observed['after_boot'] == true)},",
      "        routeModule := #{lean_bool(observed['route_module'] == true)},",
      "        dynamicOption := #{lean_bool(observed['dynamic_option'] == true)},",
      "        hasPaths := #{lean_bool(paths.any?)},",
      "        hasOptions := #{lean_bool(options.any?)},",
      "        methods := [#{expected_methods.join(', ')}] }",
      "      { application := #{lean_option(single_type(declarations, '::Rails', :application, :singleton))},",
      "        routes := #{lean_option(single_type(declarations, '::Rails::Application', :routes))},",
      "        urlHelpers := #{lean_option(single_type(declarations, '::Rails::_ApplicationRoutes', :url_helpers))},",
      "        config := #{lean_option(single_type(declarations, '::Rails::Application', :config))},",
      "        methods := [#{written_methods.join(', ')}] } = true := by decide",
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

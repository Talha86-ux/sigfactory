# frozen_string_literal: true

# The contract of route parameters: `params[:key]` in a controller is a
# String where every route that reaches the read gives `:key` as a
# required segment of its path. README.md beside this file says what it
# stands on.
#
# Boundary: this file reads the application's files, what the conformance
# saw in the booted application, and the controllers that
# strong_parameters stands on, and writes signatures. It boots no
# application; route_parameters_conformance.rb does.

require_relative "../../../contract"
require_relative "route_reach"

module Contracts
  class RouteParameters < Contract
    about "A read of params[:key] in a controller: a String where every route that reaches it gives :key as a required path segment."
    # It types the params of the controllers that strong_parameters stands on.
    after "routes"

    stands_on "actionpack",
      "lib/action_dispatch/journey/router.rb" => [
        "path_parameters = req_params.merge r.defaults", "if val = match_data[index]",
        "CGI.unescapeURIComponent(val)", "path_parameters[name.to_sym] = val"
      ],
      "lib/action_dispatch/http/parameters.rb" => [
        "def parameters", "request_parameters.merge(query_parameters)", "params.merge!(path_parameters)"
      ],
      "lib/action_controller/metal/params_wrapper.rb" => ["request.parameters.merge! wrapped_hash"],
      "lib/action_controller/metal/strong_parameters.rb" => [
        "def params", "Parameters.new(request.parameters, context)", "def [](key)",
        "convert_hashes_to_parameters(key, @parameters[key])"
      ]
    at_run_time "the routes the application draws", guarded: "the conformance reads the routes of the booted application and of each engine it mounts"
    at_run_time "the classes a route dispatches to", guarded: "the conformance reads the ancestors of each dispatched class in the booted application"
    at_run_time "the key params wrapping writes", guarded: "a read of the key a dispatched class wraps its parameters in stays wide"
    # Only the booted application says which routes it draws and which
    # classes they reach.
    observed_by "route_parameters_conformance", on: :application
    assumes "a library calls a method of a controller by name only where one of its own modules or classes defines that name",
      "a controller of a gem that inherits a controller of the application defines the actions its routes name",
      "a Rack application mounted in the routes that is no engine runs no controller of the application",
      "no code outside the controllers, their views, and the modules the controllers include writes the parameters of a request"

    # The names that a view or a helper calls on its controller.
    asks("app/{views,helpers}/**/*.*") { |texts| RouteReach.controller_calls(texts) }

    KEY = /\A[a-z_][a-z0-9_]*\z/

    def self.write(page)
      parameters = page.report[:contracts].fetch(:strong_parameters)
      rows = parameters.fetch(:controllers)
      page.stop("no verified controller ancestry") unless parameters[:sources]
      page.stop("no controller") if rows.empty?
      observed = page.observed
      views = page.asked.fetch("app/{views,helpers}/**/*.*") || { "names" => [], "dynamic" => false }
      summary = RouteReach.summary(page.files.select { |path, _| path.start_with?("app/") })
      reads = RouteReach.held(summary, observed, views)
      parents = rows.to_h { [_1[:owner], _1[:parent]] }
      # A class that defines params itself keeps its own; a key that is no
      # plain name has no symbol literal to write.
      own = summary.fetch("classes").select { |_, entry| entry.fetch("methods").key?("params") || entry.fetch("methods").key?("params=") }.keys
      writable = parents.keys - own
      reads = reads.transform_values { |list| list.map { |read| read.fetch("key")&.match?(KEY) || read["reason"] ? read : read.merge("reason" => "the key is no plain name", "cleared" => false) } }
      typed = RouteReach.typed(reads, parents, writable)
      listed = reads.flat_map do |owner, list|
        holder = RouteReach.holder(owner, typed, parents)
        list.map { _1.merge("owner" => owner, "holder" => holder) }
      end
      page.note(reads: listed, typed:, routes: observed.fetch("routes").size)
      return if typed.empty?
      rbs = +""
      typed.sort.each do |owner, keys|
        interface = interface(owner)
        readers = keys.map { "(:#{_1} | \"#{_1}\") -> ::String" } + ["(::String | ::Symbol) -> ::ActionController::parameter_value"]
        rbs << "interface #{interface}\n  def []: #{readers.join("\n        | ")}\nend\n"
        rbs << "class ::#{owner}\n  def params: () -> (::ActionController::Parameters & #{interface})\nend\n"
      end
      page.add(rbs)
    end

    def self.interface(owner) = "::_#{owner.gsub('::', '_')}RouteParameters"

    # Each typed key on the class that holds it, as a String, and the
    # general reader for a key the routes do not give.
    def self.examples(probe, report)
      report.fetch("typed").sort.first(3).each do |owner, keys|
        probe.inherits owner
        key = keys.first
        probe.accepts "params[:#{key}]", as: "::String"
        probe.accepts "params[\"#{key}\"]", as: "::String"
        probe.refuses "params[:#{key}]", as: "::Integer"
        probe.accepts "params[:route_parameters_probe]", as: "::ActionController::parameter_value"
        probe.refuses "params[:route_parameters_probe]", as: "::String"
        break
      end
    end

    # Lean decides that each key the written signatures type for a class
    # is one that every read under that class's params holds: nothing on
    # its way writes it, and every route that reaches it gives the key as
    # a required segment.
    def self.certify(lean, report, signatures)
      written = report.fetch("typed").keys.sort.map do |owner|
        returned = signatures.returns(owner, :params) or raise "No params signature on #{owner}"
        interface = returned[/& (::_\w+RouteParameters)\)?\z/, 1] or raise "Unexpected params type on #{owner}"
        keys = signatures.overloads(interface, :[]).filter_map { _1[/\A\(:(\w+) \| "\1"\) -> ::String\z/, 1] }
        lean.tuple(lean.word(owner), lean.words(keys))
      end
      reads = report.fetch("reads").select { _1["holder"] && _1["key"] }.map do |read|
        lean.record(holder: lean.word(read.fetch("holder")), key: lean.word(read.fetch("key")),
          cleared: read.fetch("cleared").to_s,
          routes: lean.list(read.fetch("routes").map { lean.words(_1) }))
      end
      lean.decide "accepts", lean.list(written), lean.list(reads),
        about: "Each typed key is held by every read under its class's params."
    end
  end
end

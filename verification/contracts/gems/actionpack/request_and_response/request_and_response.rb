# frozen_string_literal: true

# The contract of the request and the response that a controller reads
# inside a request: the env hash, xhr?, the path, the user agent, and the
# headers of each. A value read from the env or from a header is untyped.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads the report of the parameter contract and what
# the conformance saw, and writes signatures. It loads no gem of the
# application; request_and_response_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class RequestAndResponse < Contract
    about "The request and the response of a controller inside a request: env is the Rack env hash, xhr? a bool, " \
      "path and fullpath Strings, user_agent and each header untyped, and the response's headers a Rack::Headers."
    after "flash_and_session"

    stands_on "actionpack",
      "lib/action_dispatch/http/request.rb" => [
        "@headers ||= Http::Headers.new(self)", "@fullpath ||= super",
        "/XMLHttpRequest/i.match?(get_header(\"HTTP_X_REQUESTED_WITH\"))"
      ],
      "lib/action_dispatch/http/headers.rb" => [
        "@req.get_header env_name(key)", "@req.set_header env_name(key), value"
      ],
      "lib/action_dispatch/http/response.rb" => ["@headers = Headers.new"],
      "lib/action_controller/metal.rb" => ["ActionController::Metal#initialize: @_request = nil",
        "ActionController::Metal#set_request!: @_request = request", "ActionController::Metal#dispatch: set_request!(request)",
        "ActionController::Metal#initialize: @_response = nil", "ActionController::Metal#set_response!: @_response = response",
        "ActionController::Metal#response=: set_response!(response)", "ActionController::Metal#dispatch: set_response!(response)"]
    stands_on "rack",
      "lib/rack/request.rb" => [
        "@env[name]", "script_name + path_info", "query_string.empty? ? path : \"\#{path}?\#{query_string}\"",
        "def script_name;     get_header(SCRIPT_NAME).to_s                   end",
        "def path_info;       get_header(PATH_INFO).to_s                     end",
        "def query_string;    get_header(QUERY_STRING).to_s                  end",
        "def user_agent;      get_header('HTTP_USER_AGENT')                  end"
      ],
      "lib/rack/headers.rb" => ["super(KNOWN_HEADERS[key] || key.downcase.freeze, value)"]
    # The types of a controller's request and response, which the gem
    # ships too. Each is Ruby's own reader of a variable that attr_internal
    # names: request reads @_request and response @_response. initialize
    # writes nil there; set_request!, set_response!, and the request= that
    # attr_internal makes write what they are given; response= and
    # dispatch pass what they are given on to those. The assumption below
    # says the readers are read after dispatch. The public writers are in
    # writers:, so the gem withholds a type where the app calls one.
    gives "ActionController::Metal#request", "() -> ::ActionDispatch::Request", reads: "@_request",
      by: ["ActionController::Metal#initialize", "ActionController::Metal#set_request!", "ActionController::Metal#dispatch"],
      writers: ["set_request!", "dispatch", "request="]
    gives "ActionController::Metal#response", "() -> ::ActionDispatch::Response", reads: "@_response",
      by: ["ActionController::Metal#initialize", "ActionController::Metal#set_response!", "ActionController::Metal#response=",
           "ActionController::Metal#dispatch"],
      writers: ["set_response!", "response=", "dispatch"]
    at_run_time "the controller's request and response", assumed: "the controller runs inside a request that dispatch set, so " \
      "request and response are there; in a class body, in initialize, or on a controller made with new they are nil; " \
      "and the app never calls set_request!, request=, set_response!, response=, or dispatch through a name built at run time, which sigfactory cannot see"
    at_run_time "the env hash", free: "a value read from the env or from a header is untyped, so the types say nothing of what " \
      "the server or a middleware put there"
    # It reads the readers on a request and a response of the booted application.
    observed_by "request_and_response_conformance"
    assumes "standard Rails request dispatch: the controller runs inside a request",
      "the response's headers are Rack's Headers, as on Rack 3"

    # The env is the Rack env hash, keyed by String. A header of the request
    # is read by its name, which env_name converts with to_s; the response's
    # headers are a Hash with String keys, which []= downcases.
    SIGNATURES = <<~RBS
      module ::Rack
        class Headers < ::Hash[::String, untyped]
        end
      end
      module ::ActionDispatch
        module Http
          class Headers
            def []: (::String | ::Symbol) -> untyped
            def []=: (::String | ::Symbol, untyped) -> untyped
          end
        end
        class Request
          def env: () -> ::Hash[::String, untyped]
          def xml_http_request?: () -> bool
          def xhr?: () -> bool
          def path: () -> ::String
          def fullpath: () -> ::String
          def user_agent: () -> untyped
          def headers: () -> ::ActionDispatch::Http::Headers
        end
        class Response
          def headers: () -> ::Rack::Headers
        end
      end
    RBS

    def self.write(page)
      page.stop("no verified controller ancestry") unless page.wrote("strong_parameters")
      page.observed(**SEEN)
      before = page.text
      page.add(SIGNATURES)
      # The cookies contract may have declared the request reader already.
      readers = { "request" => "::ActionDispatch::Request", "response" => "::ActionDispatch::Response" }
        .reject { |name, type| before.include?("  def #{name}: () -> #{type}\n") }
      return if readers.empty?
      page.add("class ::ActionController::Base\n#{readers.map { "  def #{_1}: () -> #{_2}\n" }.join}end\n")
    end

    # What the conformance must see: the classes of the request and the
    # response a controller reads, of env and of each header set, what xhr?
    # gives with and without the header, path and fullpath, and what a
    # request header and a response header read back after a write.
    SEEN = {
      "classes" => ["ActionDispatch::Request", "ActionDispatch::Response", "Hash", "ActionDispatch::Http::Headers", "Rack::Headers"],
      "xhr" => [true, false], "paths" => ["/parcels", "/parcels?page=2"], "agent" => [nil, "Courier"],
      "headers" => ["stamped", "stamped", ["x-parcel"]]
    }.freeze

    # Lean holds what the conformance saw to the model, which replays its
    # requests, and the class of each reader it saw to the class the
    # written signature names. READERS follow the order of SEEN["classes"].
    READERS = [%w[ActionController::Base request], %w[ActionController::Base response], %w[ActionDispatch::Request env],
      %w[ActionDispatch::Request headers], %w[ActionDispatch::Response headers]].freeze

    def self.certify(lean, report, signatures)
      seen = report.fetch("observations")
      written = READERS.map do |owner, name|
        result = signatures.overloads(owner, name).first.to_s[/-> (.+)\z/, 1].to_s
        result.delete_prefix("::").sub(/\[.*\z/, "")
      end
      classes = seen.fetch("classes").zip(written).map { |pair| lean.tuple(*pair.map { lean.string(_1.to_s) }) }
      text = ->(value) { value.nil? ? "none" : "(some #{lean.string(value)})" }
      bools = ->(two) { lean.tuple(*two.map { _1 == true ? "true" : "false" }) }
      request_header, env_header, response_keys = seen.fetch("headers")
      record = lean.record(xhr: bools.(seen.fetch("xhr")), paths: lean.tuple(*seen.fetch("paths").map { lean.string(_1) }),
        agent: lean.tuple(*seen.fetch("agent").map(&text)),
        headers: lean.tuple(text.(request_header), text.(env_header), lean.list(response_keys.map { lean.string(_1) })))
      lean.decide "agrees", "(#{lean.list(classes)} : List (String × String))", "(#{record} : Seen)",
        about: "The conformance saw the classes the signatures name, and the values the model gives for its requests."
    end

    def self.examples(probe, _report)
      probe.inherits "::ActionController::Base"
      probe.accepts 'request.env["HTTP_HOST"]', as: "untyped"
      probe.accepts 'request.env["sigfactory.seen"] = true', as: "untyped"
      probe.accepts "request.xhr?", as: "bool"
      probe.accepts "request.path.start_with?(\"/\")", as: "bool"
      probe.accepts "request.fullpath", as: "::String"
      probe.accepts "request.user_agent", as: "untyped"
      probe.accepts 'request.headers["X-Parcel"] = "stamped"', as: "untyped"
      probe.accepts 'response.headers["X-Parcel"] = "stamped"', as: "::String"
      probe.refuses "request.path", as: "::Integer"
      probe.refuses "request.xhr?", as: "::String"
      probe.refuses "request.headers[1]", as: "untyped", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "response.headers[1] = 2", as: "untyped", because: "Ruby::ArgumentTypeMismatch"
    end
  end
end

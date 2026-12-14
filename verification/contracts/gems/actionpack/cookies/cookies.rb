# frozen_string_literal: true

# The contract of request cookies and cookie jars: the parsed header gives
# strings or nil, the jar of a controller is the request's jar, and the
# chained jars are named by their classes. A read from a jar stays `top`.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads the report of the parameter contract and what
# the conformance saw, and writes signatures. It loads no gem of the
# application; cookies_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class Cookies < Contract
    about "Request cookies and cookie jars: the parsed header gives a String or nil, a controller's cookies are the request's jar, " \
      "and permanent, signed, and encrypted give their jars."
    after "controller_tests"

    stands_on "actionpack",
      "lib/action_controller/base.rb" => ["include Cookies"],
      "lib/action_controller/metal.rb" => ["attr_internal :request", "def set_request!(request) # :nodoc:"],
      "lib/action_controller/metal/cookies.rb" => ["def cookies # :doc:", "request.cookie_jar"],
      "lib/action_dispatch/http/request.rb" => ["include Rack::Request::Helpers"],
      "lib/action_dispatch/middleware/cookies.rb" => [
        "self.cookie_jar = Cookies::CookieJar.build(self, cookies)", "include RequestCookieMethods",
        "@cookies[name.to_s]", "@cookies[name.to_s] = value", "value = options[:value]",
        "@permanent ||= PermanentCookieJar.new(self)", "@signed ||= SignedKeyRotatingCookieJar.new(self)",
        "@encrypted ||= EncryptedKeyRotatingCookieJar.new(self)", "value = serializer.load(dumped)"
      ]
    stands_on "rack",
      "lib/rack/request.rb" => ["hash.replace Utils.parse_cookies_header(string)", "string = get_header(HTTP_COOKIE)"],
      "lib/rack/utils.rb" => ["def parse_cookies_header(value)", "key, value = cookie.split('=', 2)",
        "cookies[key] = (unescape(value) rescue value) unless cookies.key?(key)"]
    # It reads the header and the jars of a request on the booted application.
    observed_by "cookies_conformance"
    assumes "standard Rails request and cookie dispatch", "Rack cookie cache derives from an HTTP header",
      "no middleware or application replacement of Rack's parsed cookie cache"

    SIGNATURES = <<~RBS
      module ::ActionDispatch
        class Request
          def cookies: () -> ::Hash[::String, ::String?]
          def cookie_jar: () -> ::ActionDispatch::Cookies::CookieJar
        end
        class Cookies
          type cookie_name = ::String | ::Symbol
          module ChainedCookieJars
            def permanent: () -> ::ActionDispatch::Cookies::PermanentCookieJar
            def signed: () -> ::ActionDispatch::Cookies::SignedKeyRotatingCookieJar
            def encrypted: () -> ::ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar
          end
          class CookieJar
            include ChainedCookieJars
            def []: (cookie_name) -> top
            def []=: (cookie_name, top) -> void
          end
          class AbstractCookieJar
            include ChainedCookieJars
            def []: (cookie_name) -> top
            def []=: (cookie_name, top) -> void
          end
          class PermanentCookieJar < AbstractCookieJar
          end
          class SignedKeyRotatingCookieJar < AbstractCookieJar
          end
          class EncryptedKeyRotatingCookieJar < AbstractCookieJar
          end
        end
      end
      class ::ActionController::Base
        def request: () -> ::ActionDispatch::Request
        private def cookies: () -> ::ActionDispatch::Cookies::CookieJar
      end
    RBS

    def self.write(page)
      # The controllers are declared with their parents by the parameter
      # contract; with no such ancestry there is no controller to type.
      page.stop("no verified controller ancestry") unless page.report.dig(:contracts, :strong_parameters, :sources)
      seen = page.observed
      page.add(SIGNATURES)
      page.note(observation: seen,
        unresolved_values: ["in-memory jar writes can hold arbitrary Ruby objects", "decoded values depend on the serializer and writers"])
    end

    SIGNED = "::ActionDispatch::Cookies::SignedKeyRotatingCookieJar"

    def self.examples(probe, _report)
      probe.inherits "::ActionController::Base"
      probe.accepts 'request.cookies["flag"]', as: "::String?"
      probe.accepts "cookies.permanent.signed", as: SIGNED
      probe.accepts "cookies.encrypted", as: "::ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar"
      probe.accepts "cookies[:count] = 42", as: "void"
      probe.refuses 'request.cookies["flag"]', as: "::String"
      probe.refuses "cookies[:count]", as: "::String?"
      probe.refuses "cookies.signed[:count]", as: "::String?"
    end

    # The kind of a value the conformance saw, as the model names it.
    def self.kind(value)
      case value
      when NilClass then ".missing"
      when String then ".text"
      when Integer then ".number"
      when TrueClass, FalseClass then ".boolean"
      else ".object"
      end
    end

    # The return type of the one overload of a method, or nil.
    def self.returns(signatures, owner, name)
      methods = signatures.methods(owner, name)
      methods.first.overloads.first.method_type.type.return_type.to_s if methods.one? && methods.first.overloads.one?
    end

    def self.certify(lean, report, signatures)
      option = ->(value) { value.nil? ? "none" : "(some #{lean.word(value)})" }
      seen = report.fetch("observation")
      wire, absent = seen.fetch("initial")
      jar, permanent, signed, encrypted, permanent_signed = Array(seen["jars"])
      observed = lean.record(wire: kind(wire), absent: kind(absent), raw: kind(seen["in_memory"]), roundTrip: kind(seen["after_wire"]),
        signed: kind(seen["signed_false"]), encrypted: kind(seen["encrypted"]), invalid: kind(seen.fetch("invalid").first),
        jarClass: option.(jar), permanentClass: option.(permanent), signedClass: option.(signed),
        encryptedClass: option.(encrypted), permanentSignedClass: option.(permanent_signed))
      chain = "ActionDispatch::Cookies::ChainedCookieJars"
      written = lean.record(
        requestCookies: option.(returns(signatures, "ActionDispatch::Request", :cookies)),
        requestCookieJar: option.(returns(signatures, "ActionDispatch::Request", :cookie_jar)),
        controllerCookies: option.(returns(signatures, "ActionController::Base", :cookies)),
        cookieJarRead: option.(returns(signatures, "ActionDispatch::Cookies::CookieJar", :[])),
        abstractJarRead: option.(returns(signatures, "ActionDispatch::Cookies::AbstractCookieJar", :[])),
        permanent: option.(returns(signatures, chain, :permanent)),
        signed: option.(returns(signatures, chain, :signed)),
        encrypted: option.(returns(signatures, chain, :encrypted)))
      lean.decide "accepts", observed, written, about: "The written cookie signatures against what the conformance saw."
    end
  end
end

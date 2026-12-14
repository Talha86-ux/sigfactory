# frozen_string_literal: true

require_relative "portable_cookie_writers"

module PortableCookies
  OBSERVED_BY = %w[cookie_conformance].freeze
  MARKERS = {
    "actionpack" => {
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
    },
    "rack" => {
      "lib/rack/request.rb" => ["hash.replace Utils.parse_cookies_header(string)", "string = get_header(HTTP_COOKIE)"],
      "lib/rack/utils.rb" => ["def parse_cookies_header(value)", "key, value = cookie.split('=', 2)",
        "cookies[key] = (unescape(value) rescue value) unless cookies.key?(key)"]
    }
  }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching cookie sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources:, hex_sources: PortableCookieWriters.formatter_plan(lock, cache) }
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:observation]
    ruby = <<~RUBY
      class SigfactoryCookieProbe < ActionController::Base
        def parsed = request.cookies["flag"]
        def signed = cookies.permanent.signed
        def encrypted = cookies.encrypted
        def write_number = cookies[:count] = 42
        def wrong_parsed = request.cookies["flag"]
        def wrong_raw = cookies[:count]
        def wrong_signed = cookies.signed[:count]
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryCookieProbe < ::ActionController::Base
        def parsed: () -> ::String?
        def signed: () -> ::ActionDispatch::Cookies::SignedKeyRotatingCookieJar
        def encrypted: () -> ::ActionDispatch::Cookies::EncryptedKeyRotatingCookieJar
        def write_number: () -> void
        def wrong_parsed: () -> ::String
        def wrong_raw: () -> ::String?
        def wrong_signed: () -> ::String?
      end
    RBS
    diagnostics = Portable.measure({ "app/cookie_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [6, 7, 8].map { [_1, "Ruby::MethodBodyTypeMismatch"] }
    raise "Unexpected cookie probe diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 4, rejected: expected.size }
  end

  def self.render(lock, cache, text, output, report)
    return [text, { unresolved: "no verified controller ancestry" }] unless report[:contracts][:strong_parameters][:sources]
    conformance = File.join(output, "cookie_observations.json")
    return [text, { unresolved: "no cookie conformance" }] unless File.file?(conformance)
    observation = JSON.parse(File.read(conformance))
    return [text, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different cookie conformance sources" unless observation.slice("lock", "sources", "hex_sources") == expected
    rbs = <<~RBS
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
    assumptions = ["standard Rails request and cookie dispatch", "Rack cookie cache derives from an HTTP header",
      "no middleware or application replacement of Rack's parsed cookie cache"]
    [text + rbs, { observation:, assumptions:,
      unresolved_values: ["in-memory jar writes can hold arbitrary Ruby objects", "decoded values depend on the serializer and writers"] }]
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableCookies.plan(File.binread(lock), cache))
end

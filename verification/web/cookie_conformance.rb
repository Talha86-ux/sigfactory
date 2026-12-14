# frozen_string_literal: true

require "digest"
require "json"
require_relative "../../test/fixture/shop/config/environment"
require "action_controller"
require "securerandom"

module CookieConformance
  def self.request(header)
    env = Rack::MockRequest.env_for("/", "HTTP_COOKIE" => header)
    ActionDispatch::Request.new(Rails.application.env_config.merge(env))
  end

  def self.token(jar)
    value = jar.signed[:ticket]
    if value.blank?
      value = SecureRandom.hex(16)
      jar.permanent.signed[:ticket] = value
    end
    value
  end

  def self.observe_hex(evidence)
    method = SecureRandom.method(:hex)
    source = method.source_location&.first
    gem = Gem.loaded_specs.fetch("securerandom")
    archived = evidence.fetch("sources").fetch("lib/securerandom.rb")
    expected = evidence.fetch("formatter")
    return unless method.owner == Random::Formatter && source && expected.fetch("gem") == "ruby-#{RUBY_VERSION}" &&
      Digest::SHA256.file(source).hexdigest == expected.fetch("sha256") && archived.fetch("gem") == gem.full_name &&
      Digest::SHA256.file(File.join(gem.full_gem_path, "lib/securerandom.rb")).hexdigest == archived.fetch("sha256")

    lengths = [0, 1, 7, 16, 32].map do |bytes|
      value = SecureRandom.hex(bytes)
      raise "Unexpected hex formatter result" unless value.match?(/\A[0-9a-f]*\z/) && value.bytesize == bytes * 2
      { bytes:, length: value.bytesize }
    end
    fresh = request("").cookie_jar
    generated = token(fresh)
    again = token(request(fresh.to_header).cookie_jar)
    raise "Fresh issuer did not round-trip" unless generated.match?(/\A[0-9a-f]{32}\z/) && generated == again

    legacy = request("").cookie_jar
    legacy.signed[:ticket] = 42
    reused = token(request(legacy.to_header).cookie_jar)
    raise "Legacy value did not survive" unless reused == 42
    { lengths:, fresh_class: generated.class.name, legacy_class: reused.class.name }
  end

  def self.observe
    incoming = request("plain=hello%20world; flag")
    controller = ActionController::Base.new
    controller.set_request!(incoming)
    jar = controller.send(:cookies)
    raise "Unexpected controller cookie jar" unless jar.equal?(incoming.cookie_jar)
    initial = [incoming.cookies["plain"], incoming.cookies["flag"], jar[:absent]]
    raise "Unexpected wire cookie values" unless initial == ["hello world", nil, nil]
    jar[:plain] = 42
    in_memory = jar[:plain]
    after_wire = request(jar.to_header).cookie_jar[:plain]
    raise "Unexpected raw cookie transition" unless in_memory == 42 && after_wire == "42" &&
      incoming.cookies["plain"] == "hello world"

    jar.permanent.signed[:signed] = false
    jar.signed[:number] = 42
    jar.encrypted[:encrypted] = ["ready", 42]
    decoded = request(jar.to_header).cookie_jar
    raise "Unexpected signed cookie types" unless decoded.signed[:signed].equal?(false) && decoded.signed[:number] == 42
    raise "Unexpected encrypted cookie type" unless decoded.encrypted[:encrypted] == ["ready", 42]
    broken = request("signed=invalid; encrypted=invalid").cookie_jar
    raise "Unexpected invalid cookie types" unless broken.signed[:signed].nil? && broken.encrypted[:encrypted].nil?
    classes = [jar, jar.permanent, jar.signed, jar.encrypted, jar.permanent.signed].map { _1.class.name }
    { initial:, in_memory:, after_wire:, signed_false: decoded.signed[:signed], signed_integer: decoded.signed[:number],
      encrypted: decoded.encrypted[:encrypted], invalid: [broken.signed[:signed], broken.encrypted[:encrypted]], jars: classes }
  end
end

if $PROGRAM_NAME == __FILE__
  plan = JSON.parse(File.read(ARGV.fetch(0)))
  if plan["unresolved"]
    puts JSON.pretty_generate(plan)
  else
    sources = plan.fetch("sources")
    matched = sources.all? do |path, row|
      gem = Gem.loaded_specs.values.find { _1.full_name == row.fetch("gem") }
      gem && Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    result = if matched
               observe = defined?(RunEvidence) ? RunEvidence.method(:observing) : ->(&block) { block.call }
               data = observe.call { CookieConformance.observe }.merge(plan)
               data[:hex] = observe.call { CookieConformance.observe_hex(plan.fetch("hex_sources")) } if plan["hex_sources"]
               data
             else
               { unresolved: "cookie conformance requires matching locked source files" }
             end
    puts JSON.pretty_generate(result)
  end
end

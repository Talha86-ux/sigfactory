# frozen_string_literal: true

# Runs SecureRandom.hex on the bundle's Ruby and a signed cookie that a
# controller would fill with it through the booted application, and hands
# the contract what it saw: the length of hex for some counts of bytes, the
# class of a fresh value, and the class a legacy signed value keeps.
#
# hex is Ruby's own Random::Formatter. That file is in no gem, so its
# evidence is in the plan beside securerandom's file. When the bundle's
# Ruby has another formatter, it hands over no hex and the contract writes
# nothing, as for a file the bundle does not load.

require_relative "../../../conformance"

Contracts::Conformance.run("cookie_writers", plan: :required) do |check|
  require "action_controller"
  require "securerandom"

  request = lambda do |header|
    env = Rack::MockRequest.env_for("/", "HTTP_COOKIE" => header)
    ActionDispatch::Request.new(Rails.application.env_config.merge(env))
  end
  # The issuer the contract's audit recognizes in a controller.
  token = lambda do |jar|
    value = jar.signed[:ticket]
    if value.blank?
      value = SecureRandom.hex(16)
      jar.permanent.signed[:ticket] = value
    end
    value
  end

  method = SecureRandom.method(:hex)
  source = method.source_location&.first
  expected = check.sources.fetch("lib/securerandom.rb").fetch("formatter")
  same = method.owner == Random::Formatter && source && expected.fetch("gem") == "ruby-#{RUBY_VERSION}" &&
    Digest::SHA256.file(source).hexdigest == expected.fetch("sha256")
  hex = if same
          check.observing do
            lengths = [0, 1, 7, 16, 32].map do |bytes|
              value = SecureRandom.hex(bytes)
              check.holds("hex gives two hex digits a byte") { value.match?(/\A[0-9a-f]*\z/) && value.bytesize == bytes * 2 }
              { bytes:, length: value.bytesize }
            end
            fresh = request.("").cookie_jar
            generated = token.(fresh)
            again = token.(request.(fresh.to_header).cookie_jar)
            check.holds("a fresh issuer gives the same hex in the next request") { generated.match?(/\A[0-9a-f]{32}\z/) && generated == again }

            legacy = request.("").cookie_jar
            legacy.signed[:ticket] = 42
            reused = token.(request.(legacy.to_header).cookie_jar)
            check.holds("a legacy signed integer survives the issuer") { reused == 42 }
            { lengths:, fresh_class: generated.class.name, legacy_class: reused.class.name }
          end
        end
  check.saw(hex:)
end

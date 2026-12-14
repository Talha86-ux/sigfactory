# frozen_string_literal: true

# Emit assertion contracts after checking the standard Action Cable test adapter.
require_relative "../web/portable_parameters"

module PortableCableAssertions
  # The conformance broadcasts on the test adapter in a child process.
  OBSERVED_BY = %w[cable_assertion_conformance].freeze

  HELPER = "lib/action_cable/test_helper.rb"
  ADAPTER = "lib/action_cable/subscription_adapter/test.rb"
  TEST_CASE = "lib/action_cable/test_case.rb"
  MINITEST = "lib/minitest/assertions.rb"
  ENGINE = "lib/turbo/engine.rb"
  TURBO_HELPER = "lib/turbo/broadcastable/test_helper.rb"
  STREAM_NAME = "app/channels/turbo/streams/stream_name.rb"
  SOURCES = {
    "actioncable" => {
      HELPER => ["def assert_broadcasts(stream, number, &block)", "actual_count = new_messages.size",
        "actual_count = broadcasts(stream).size", "assert_broadcasts stream, 0, &block",
        "def assert_broadcast_on(stream, data, &block)", "assert message, error_message",
        "(old_messages + new_messages).each { |m| pubsub_adapter.broadcast(stream, m) }"],
      ADAPTER => ["class Test < Async", "broadcasts(channel) << payload", "channels_data[channel] ||= []"],
      TEST_CASE => ["class TestCase < ActiveSupport::TestCase", "include ActionCable::TestHelper"]
    },
    "minitest" => { MINITEST => ["def assert_equal exp, act, msg = nil"] }
  }.freeze
  TURBO = { "turbo-rails" => {
    ENGINE => ["include Turbo::Broadcastable::TestHelper", "if defined?(ActiveJob)"],
    TURBO_HELPER => ["include ActionCable::TestHelper", "include Turbo::Streams::StreamName"],
    STREAM_NAME => ["module Turbo::Streams::StreamName"]
  } }.freeze
  CASES = {
    "empty" => "passed", "total" => "passed", "delta" => "passed", "unrelated" => "passed",
    "restored" => "passed", "payload" => "passed", "block_payload" => "passed",
    "wrong_total" => "failed", "wrong_delta" => "failed", "wrong_payload" => "failed"
  }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SOURCES)
    return { unresolved: "missing matching cable assertion sources" } unless sources
    turbo = PortableParameters.sources(lock, cache, files: TURBO)
    turbo = nil unless turbo&.dig(ENGINE, :sha256) == "bf181d9d3e1d69aeff2acdbfc0fa001187f542e33c118ff7fec9d4e830519909"
    { lock: Digest::SHA256.hexdigest(lock), sources:, turbo: }
  end

  def self.render(signature, path, lock, cache)
    return [signature, { unresolved: "no cable assertion conformance" }] unless File.file?(path)
    conformance = JSON.parse(File.binread(path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different cable assertion sources" unless conformance.slice("lock", "sources", "turbo") == expected
    unless conformance.fetch("cases") == CASES && conformance.fetch("turbo_mixin") == !!expected.fetch("turbo")
      raise "Different cable assertion observations"
    end
    extension = +<<~RBS
      module ::ActionCable
      end
      module ::ActionCable::TestHelper
        def assert_broadcasts: (::String, ::Integer) ?{ () -> void } -> true
        def assert_no_broadcasts: (::String) ?{ () -> void } -> true
        def assert_broadcast_on: (::String, top) ?{ () -> void } -> true
      end
      class ::ActionCable::TestCase < ::ActiveSupport::TestCase
        include ::ActionCable::TestHelper
      end
    RBS
    if conformance.fetch("turbo_mixin")
      extension << <<~RBS
        class ::ActiveSupport::TestCase
          include ::ActionCable::TestHelper
        end
      RBS
    end
    [signature + extension, { observations: conformance, probes: probe(signature + extension, conformance.fetch("turbo_mixin")),
      certificate: certificate(extension) }]
  end

  def self.probe(signature, turbo)
    parent = turbo ? "ActiveSupport::TestCase" : "ActionCable::TestCase"
    ruby = <<~RUBY
      class CableAssertionProbe < #{parent}
        def total = assert_broadcasts("probe", 2)
        def delta = assert_no_broadcasts("probe") { :ignored }
        def payload = assert_broadcast_on("probe", { message: "ok" })
        def wrong_count = assert_broadcasts("probe", "two")
        def wrong_return = assert_no_broadcasts("probe")
      end
    RUBY
    rbs = <<~RBS
      class CableAssertionProbe < ::#{parent}
        def total: () -> true
        def delta: () -> true
        def payload: () -> true
        def wrong_count: () -> void
        def wrong_return: () -> ::Integer
      end
    RBS
    diagnostics = Portable.measure({ "test/cable_assertion_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[5, "Ruby::ArgumentTypeMismatch"], [6, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected cable assertion diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end

  def self.certificate(extension)
    declarations = RBS::Parser.parse_signature(extension).last
    members = declarations.find { _1.name.to_s == "::ActionCable::TestHelper" }.members
    contracts = members.map do |member|
      method = member.overloads.first.method_type
      method.type.return_type.to_s == "true" && method.block && !method.block.required
    end
    <<~LEAN
      import AssertionPath
      open Sigfactory.AssertionPath
      example : assertCount 3 3 = .passed := by decide
      example : assertCount 2 (capturedCount 1 3) = .passed := by decide
      example : assertCount 2 3 = .raised := by decide
      example : [#{contracts.join(', ')}].all id = true := by decide
    LEAN
  end
end

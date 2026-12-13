# frozen_string_literal: true

# Check the locked Active Support arithmetic used by integer duration calls.
require_relative "../web/portable_parameters"

module PortableDuration
  NUMERIC = "lib/active_support/core_ext/numeric/time.rb"
  DURATION = "lib/active_support/duration.rb"
  TIME = "lib/active_support/core_ext/time/calculations.rb"
  ZONE = "lib/active_support/time_with_zone.rb"
  SOURCES = { "activesupport" => {
    NUMERIC => ["def minutes", "ActiveSupport::Duration.minutes(self)", "alias :minute :minutes",
      "def hours", "ActiveSupport::Duration.hours(self)", "alias :hour :hours"],
    DURATION => ["def ago(time = ::Time.current)", "sum(-1, time)",
      "t.since(sign * number * 60)", "t.since(sign * number * 3600)"],
    TIME => ["def current", "::Time.zone ? ::Time.zone.now : ::Time.now", "def since(seconds)"],
    ZONE => ["alias_method :since, :+"]
  } }.freeze
  UNITS = { "minute" => 60, "minutes" => 60, "hour" => 3600, "hours" => 3600 }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SOURCES)
    return { unresolved: "missing matching Active Support duration sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  def self.render(signature, replay_path, lock, cache)
    return [signature, { unresolved: "no duration replay" }] unless File.file?(replay_path)
    replay = JSON.parse(File.binread(replay_path))
    return [signature, replay.transform_keys(&:to_sym)] if replay["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different duration sources" unless replay.slice("lock", "sources") == expected
    rows = replay.fetch("units")
    raise "Different duration observations" unless rows == UNITS && replay.fetch("explicit") == %w[time zoned] &&
      replay.fetch("implicit") == %w[time zoned]
    extension = +<<~RBS
      module ::ActiveSupport
      end
      class ::ActiveSupport::TimeWithZone
      end
      class ::ActiveSupport::Duration
        def ago: () -> (::Time | ::ActiveSupport::TimeWithZone)
               | (::Time) -> ::Time
               | (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
      end
      class ::Integer
    RBS
    UNITS.each_key { |method| extension << "  def #{method}: () -> ::ActiveSupport::Duration\n" }
    extension << "end\n"
    [signature + extension, { observations: replay, probes: probe(extension) }]
  end

  def self.probe(signatures)
    ruby = <<~RUBY
      class DurationProbe
        def plain(time) = 2.minutes.ago(time)
        def zoned(time) = 1.hour.ago(time)
        def either = 1.minute.ago
        def wrong_input = 1.hours.ago("today")
        def wrong_result = 1.hour.ago
      end
    RUBY
    rbs = <<~RBS
      class DurationProbe
        def plain: (::Time) -> ::Time
        def zoned: (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
        def either: () -> (::Time | ::ActiveSupport::TimeWithZone)
        def wrong_input: () -> void
        def wrong_result: () -> ::Integer
      end
    RBS
    diagnostics = Portable.measure({ "app/duration_probe.rb" => ruby }, signatures + rbs).fetch(:diagnostics)
    expected = [[5, "Ruby::UnresolvedOverloading"], [6, "Ruby::MethodBodyTypeMismatch"]]
    raise "Unexpected duration diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 3, rejected: expected.size }
  end

  def self.certificate(replay)
    explicit = replay.fetch("explicit").map { ".#{_1}" }.join(", ")
    implicit = replay.fetch("implicit").map { ".#{_1}" }.join(", ")
    units = replay.fetch("units").map do |unit, seconds|
      kind = %w[minute minutes].include?(unit) ? "minute" : "hour"
      "(.#{kind}, #{seconds})"
    end.join(", ")
    <<~LEAN
      import Duration
      open Railscan.Duration
      example : checkUnits [#{units}] = true := by decide
      example : checkOrigins [#{explicit}] [#{implicit}] = true := by decide
    LEAN
  end
end

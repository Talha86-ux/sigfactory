# frozen_string_literal: true

# Check the locked Active Support arithmetic used by integer duration calls.
require_relative "../web/portable_parameters"

module PortableDuration
  OBSERVED_BY = %w[duration_conformance].freeze
  NUMERIC = "lib/active_support/core_ext/numeric/time.rb"
  DURATION = "lib/active_support/duration.rb"
  TIME = "lib/active_support/core_ext/time/calculations.rb"
  ZONE = "lib/active_support/time_with_zone.rb"
  SOURCES = { "activesupport" => {
    NUMERIC => ["def minutes", "ActiveSupport::Duration.minutes(self)", "alias :minute :minutes",
      "def hours", "ActiveSupport::Duration.hours(self)", "alias :hour :hours",
      "def days", "ActiveSupport::Duration.days(self)", "alias :day :days"],
    DURATION => ["def since(time = ::Time.current)", "sum(1, time)", "alias :from_now :since",
      "def ago(time = ::Time.current)", "sum(-1, time)",
      "t.since(sign * number * 60)", "t.since(sign * number * 3600)"],
    TIME => ["def current", "::Time.zone ? ::Time.zone.now : ::Time.now", "def since(seconds)"],
    ZONE => ["alias_method :since, :+"]
  } }.freeze
  # A day is a fixed 86400 seconds in this constructor, the same shape as
  # hours. Months and years stay out: they are defined on Integer, and a
  # calendar month is not that fixed length.
  UNITS = { "minute" => 60, "minutes" => 60, "hour" => 3600, "hours" => 3600,
    "day" => 86_400, "days" => 86_400 }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SOURCES)
    return { unresolved: "missing matching Active Support duration sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  def self.render(signature, conformance_path, lock, cache)
    return [signature, { unresolved: "no duration conformance" }] unless File.file?(conformance_path)
    conformance = JSON.parse(File.binread(conformance_path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different duration sources" unless conformance.slice("lock", "sources") == expected
    rows = conformance.fetch("units")
    raise "Different duration observations" unless rows == UNITS && conformance.fetch("explicit") == %w[time zoned] &&
      conformance.fetch("implicit") == %w[time zoned] && conformance.fetch("later") == { "explicit" => %w[time zoned], "implicit" => %w[time zoned] }
    extension = +<<~RBS
      module ::ActiveSupport
      end
      class ::ActiveSupport::TimeWithZone
      end
      class ::ActiveSupport::Duration
        def ago: () -> (::Time | ::ActiveSupport::TimeWithZone)
               | (::Time) -> ::Time
               | (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
        def since: () -> (::Time | ::ActiveSupport::TimeWithZone)
                 | (::Time) -> ::Time
                 | (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
        def from_now: () -> (::Time | ::ActiveSupport::TimeWithZone)
                    | (::Time) -> ::Time
                    | (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
      end
      class ::Integer
    RBS
    UNITS.each_key { |method| extension << "  def #{method}: () -> ::ActiveSupport::Duration\n" }
    extension << "end\n"
    [signature + extension, { observations: conformance, probes: probe(extension) }]
  end

  def self.probe(signatures)
    ruby = <<~RUBY
      class DurationProbe
        def plain(time) = 2.minutes.ago(time)
        def zoned(time) = 1.hour.ago(time)
        def either = 1.minute.ago
        def by_day(time) = 2.days.ago(time)
        def wrong_input = 1.hours.ago("today")
        def wrong_result = 1.hour.ago
        def wrong_unit = 1.dayz
        def later(time) = 2.days.from_now(time)
        def later_either = 1.day.since
        def later_wrong = 1.day.from_now("today")
      end
    RUBY
    rbs = <<~RBS
      class DurationProbe
        def plain: (::Time) -> ::Time
        def zoned: (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
        def either: () -> (::Time | ::ActiveSupport::TimeWithZone)
        def by_day: (::Time) -> ::Time
        def wrong_input: () -> void
        def wrong_result: () -> ::Integer
        def wrong_unit: () -> ::ActiveSupport::Duration
        def later: (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
        def later_either: () -> (::Time | ::ActiveSupport::TimeWithZone)
        def later_wrong: () -> void
      end
    RBS
    diagnostics = Portable.measure({ "app/duration_probe.rb" => ruby }, signatures + rbs).fetch(:diagnostics)
    expected = [[6, "Ruby::UnresolvedOverloading"], [7, "Ruby::MethodBodyTypeMismatch"], [8, "Ruby::NoMethod"], [11, "Ruby::UnresolvedOverloading"]]
    raise "Unexpected duration diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 6, rejected: expected.size }
  end

  def self.certificate(conformance)
    explicit = conformance.fetch("explicit").map { ".#{_1}" }.join(", ")
    implicit = conformance.fetch("implicit").map { ".#{_1}" }.join(", ")
    units = conformance.fetch("units").map do |unit, seconds|
      kind = { "minute" => "minute", "minutes" => "minute", "hour" => "hour", "hours" => "hour",
        "day" => "day", "days" => "day" }.fetch(unit)
      "(.#{kind}, #{seconds})"
    end.join(", ")
    <<~LEAN
      import Duration
      open Sigfactory.Duration
      example : checkUnits [#{units}] = true := by decide
      example : checkOrigins [#{explicit}] [#{implicit}] = true := by decide
    LEAN
  end
end

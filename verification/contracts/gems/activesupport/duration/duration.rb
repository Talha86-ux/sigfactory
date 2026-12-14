# frozen_string_literal: true

# The contract of integer durations: `1.minute` to `2.days` give a
# Duration, and `ago`, `since`, and `from_now` give a Time or a
# TimeWithZone by the reference they get. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads the locked source and what the conformance
# saw, and writes signatures. It loads no gem of the application;
# duration_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class Duration < Contract
    about "Integer durations: 1.minute to 2.days give a Duration, and ago, since, and from_now give a Time or a TimeWithZone."
    # Beside the application's surface, where the chain declared it.
    after "application_surface"

    stands_on "activesupport",
      "lib/active_support/core_ext/numeric/time.rb" => ["def minutes", "ActiveSupport::Duration.minutes(self)", "alias :minute :minutes",
        "def hours", "ActiveSupport::Duration.hours(self)", "alias :hour :hours",
        "def days", "ActiveSupport::Duration.days(self)", "alias :day :days"],
      "lib/active_support/duration.rb" => ["def since(time = ::Time.current)", "sum(1, time)", "alias :from_now :since",
        "def ago(time = ::Time.current)", "sum(-1, time)",
        "t.since(sign * number * 60)", "t.since(sign * number * 3600)"],
      "lib/active_support/core_ext/time/calculations.rb" => ["def current", "::Time.zone ? ::Time.zone.now : ::Time.now", "def since(seconds)"],
      "lib/active_support/time_with_zone.rb" => ["alias_method :since, :+"]
    # It runs each unit and each of the three methods on the bundle's own Active Support.
    observed_by "duration_conformance"

    # A day is a fixed 86400 seconds in this constructor, the same shape as
    # hours. Months and years stay out: they are defined on Integer, and a
    # calendar month is not that fixed length.
    UNITS = { "minute" => 60, "minutes" => 60, "hour" => 3600, "hours" => 3600,
      "day" => 86_400, "days" => 86_400 }.freeze
    # What a reference gives back: a Time for a Time, a zoned time for a
    # zoned time. With no reference it is one or the other by Time.zone.
    ORIGINS = %w[time zoned].freeze

    def self.write(page)
      seen = page.observed
      raise "Different duration observations" unless seen.fetch("units") == UNITS && seen.fetch("explicit") == ORIGINS &&
        seen.fetch("implicit") == ORIGINS && seen.fetch("later") == { "explicit" => ORIGINS, "implicit" => ORIGINS }
      page.add(<<~RBS)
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
      UNITS.each_key { |method| page.add("  def #{method}: () -> ::ActiveSupport::Duration\n") }
      page.add("end\n")
      page.note(observations: seen)
    end

    EITHER = "(::Time | ::ActiveSupport::TimeWithZone)"
    ZONED = "::ActiveSupport::TimeWithZone"

    def self.examples(probe, report)
      return unless report[:observations]
      probe.accepts "2.minutes.ago(time)", time: "::Time", as: "::Time"
      probe.accepts "1.hour.ago(time)", time: ZONED, as: ZONED
      probe.accepts "1.minute.ago", as: EITHER
      probe.accepts "2.days.ago(time)", time: "::Time", as: "::Time"
      probe.refuses '1.hours.ago("today")', because: "Ruby::UnresolvedOverloading"
      probe.refuses "1.hour.ago", as: "::Integer"
      probe.refuses "1.dayz", as: "::ActiveSupport::Duration", because: "Ruby::NoMethod"
      probe.accepts "2.days.from_now(time)", time: ZONED, as: ZONED
      probe.accepts "1.day.since", as: EITHER
      probe.refuses '1.day.from_now("today")', because: "Ruby::UnresolvedOverloading"
    end

    # The Lean model has one unit for the singular and the plural name.
    KINDS = { "minute" => "minute", "minutes" => "minute", "hour" => "hour", "hours" => "hour",
      "day" => "day", "days" => "day" }.freeze

    def self.certify(lean, report, _signatures)
      seen = report["observations"] or return
      units = seen.fetch("units").map { |unit, seconds| "(.#{KINDS.fetch(unit)}, #{Integer(seconds)})" }
      lean.decide "checkUnits", lean.list(units), about: "The seconds of each unit, as the conformance measured them."
      lean.decide "checkOrigins", origins(lean, seen.fetch("explicit")), origins(lean, seen.fetch("implicit")),
        about: "What ago gives with a reference and with none."
    end

    # Lean refuses a name that is no origin of its model.
    def self.origins(lean, names) = lean.list(names.map { ".#{_1}" })
  end
end

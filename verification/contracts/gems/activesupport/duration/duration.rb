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
require_relative "../../../class_body"

module Contracts
  class Duration < Contract
    about "Integer durations: 1.minute to 2.days give a Duration, and ago, since, and from_now give a Time or a TimeWithZone."
    # Beside the application's surface, where the chain declared it.
    after "application_surface"

    at_run_time "Time.zone and Time.current", free: "The default clock gives a Time or a TimeWithZone. The signatures allow both when the caller supplies no time."
    at_run_time "Duration @parts and value", assumed: "The stored units and their numeric counts agree with the duration built by the constructor."
    at_run_time "Duration::Scalar and numeric coercion", assumed: "Coercion compares the stored values and keeps the usual numeric comparison rules."

    # The singular names of the weeks, months, and years are aliases in the
    # class body, which no marker can name, so the blocks read them.
    stands_on "activesupport",
      "lib/active_support/core_ext/numeric/time.rb" => ["def minutes", "ActiveSupport::Duration.minutes(self)", "alias :minute :minutes",
        "def hours", "ActiveSupport::Duration.hours(self)", "alias :hour :hours",
        "def days", "ActiveSupport::Duration.days(self)", "alias :day :days",
        "def weeks", "ActiveSupport::Duration.weeks(self)"] do |source|
      { aliases: ClassBody.aliases(source, "Numeric") }
    end
    stands_on "activesupport",
      "lib/active_support/core_ext/integer/time.rb" => ["def months", "ActiveSupport::Duration.months(self)",
        "def years", "ActiveSupport::Duration.years(self)"] do |source|
      { aliases: ClassBody.aliases(source, "Integer") }
    end
    derives "the singular names of weeks, months, and years, read from the aliases of the locked class bodies"
    # Float#< and its kin hand a Duration to its coerce, which wraps the
    # number in a Scalar that compares the two values.
    stands_on "activesupport",
      "lib/active_support/duration.rb" => ["def since(time = ::Time.current)", "sum(1, time)", "alias :from_now :since",
        "def ago(time = ::Time.current)", "sum(-1, time)",
        "t.since(sign * number * 60)", "t.since(sign * number * 3600)",
        "def coerce(other) # :nodoc:", "ActiveSupport::Duration#coerce: [Scalar.new(other), self]",
        "ActiveSupport::Duration::Scalar#<=>: if Scalar === other || Duration === other",
        "ActiveSupport::Duration::Scalar#<=>: value <=> other.value"],
      "lib/active_support/core_ext/time/calculations.rb" => ["def current", "::Time.zone ? ::Time.zone.now : ::Time.now", "def since(seconds)"],
      "lib/active_support/time_with_zone.rb" => ["alias_method :since, :+"]
    # It runs each unit and each of the three methods on the bundle's own Active Support.
    observed_by "duration_conformance"
    assumes "Float and Integer compare with a value that is no Numeric through that value's coerce, and raise when the comparison gives nil"

    # A day is a fixed 86400 seconds in this constructor, the same shape as
    # hours. Months and years stay out: they are defined on Integer, and a
    # calendar month is not that fixed length.
    UNITS = { "minute" => 60, "minutes" => 60, "hour" => 3600, "hours" => 3600,
      "day" => 86_400, "days" => 86_400 }.freeze
    # What a reference gives back: a Time for a Time, a zoned time for a
    # zoned time. With no reference it is one or the other by Time.zone.
    ORIGINS = %w[time zoned].freeze
    # The calendar names the contract types, each with the method it names
    # when it is an alias. Their length is not fixed, so they stay out of UNITS.
    CALENDAR = { "week" => "weeks", "month" => "months", "months" => nil, "year" => "years", "years" => nil }.freeze
    COMPARISONS = %w[< <= > >=].freeze
    # What the gems must show before the signatures say it. A number below
    # one minute and one above it, compared with one minute.
    SEEN = { units: UNITS, explicit: ORIGINS, implicit: ORIGINS, later: { "explicit" => ORIGINS, "implicit" => ORIGINS },
      calendar: CALENDAR.keys.to_h { [_1, "ActiveSupport::Duration"] },
      compared: %w[Float Integer].to_h { [_1, COMPARISONS.to_h { |operator| [operator, operator.start_with?("<") ? [true, false] : [false, true]] }] } }.freeze

    def self.write(page)
      page.observed(**SEEN)
      aliases = page.sources.values.flat_map { _1.fetch(:aliases, []) }
      calendar = CALENDAR.select { |name, target| target.nil? || aliases.include?([name, target]) }.keys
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
      (UNITS.keys + calendar).each { |method| page.add("  def #{method}: () -> ::ActiveSupport::Duration\n") }
      page.add("end\n")
      %w[::Float ::Integer].each do |owner|
        page.add("class #{owner}\n")
        COMPARISONS.each { page.add("  def #{_1}: (::ActiveSupport::Duration) -> bool\n      | ...\n") }
        page.add("end\n")
      end
    end

    EITHER = "::Time | ::ActiveSupport::TimeWithZone"
    ZONED = "::ActiveSupport::TimeWithZone"

    def self.examples(probe, _report)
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
      probe.accepts "3.months.ago(time)", time: "::Time", as: "::Time"
      probe.accepts "1.week.ago", as: EITHER
      probe.accepts "(now - time) < 24.hours", now: "::Time", time: "::Time", as: "bool"
      probe.accepts "count >= 1.year", count: "::Integer", as: "bool"
      probe.refuses "1.year", as: "::Integer"
    end

    # The Lean model has one unit for the singular and the plural name.
    KINDS = { "minute" => "minute", "minutes" => "minute", "hour" => "hour", "hours" => "hour",
      "day" => "day", "days" => "day" }.freeze

    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      units = seen.fetch("units").map { |unit, seconds| lean.tuple(lean.tag(KINDS.fetch(unit)), Integer(seconds)) }
      lean.decide "checkUnits", lean.list(units), about: "The seconds of each unit, as the conformance measured them."
      # Lean refuses a name that is no origin of its model.
      lean.decide "checkOrigins", lean.tags(seen.fetch("explicit")), lean.tags(seen.fetch("implicit")),
        about: "What ago gives with a reference and with none."
    end
  end
end

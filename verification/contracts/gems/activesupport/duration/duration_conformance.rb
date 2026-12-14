# frozen_string_literal: true

# Runs the units and `ago`, `since`, and `from_now` on the bundle's own
# Active Support, and hands the contract what it saw: the seconds of each
# unit, and the kind of time each method gave with a reference and with
# none. It loads Active Support alone, and no application.

require_relative "../../../conformance"

Contracts::Conformance.run("duration", application: false, plan: :required) do |check|
  require "active_support/all"

  gem = Gem.loaded_specs.fetch("activesupport")
  numeric, duration, time, zone = %w[core_ext/numeric/time.rb duration.rb core_ext/time/calculations.rb time_with_zone.rb]
    .map { File.join(gem.full_gem_path, "lib/active_support", _1) }
  active = [[1.method(:minute), numeric], [1.method(:minutes), numeric], [1.method(:hour), numeric],
    [1.method(:hours), numeric], [1.method(:day), numeric], [1.method(:days), numeric],
    [ActiveSupport::Duration.instance_method(:ago), duration],
    [ActiveSupport::Duration.instance_method(:since), duration], [ActiveSupport::Duration.instance_method(:from_now), duration],
    [Time.method(:current), time], [Time.instance_method(:since), time],
    [ActiveSupport::TimeWithZone.instance_method(:since), zone]]
  check.holds("each method the contract reads is the one of the locked file") do
    active.all? { |method, path| method.source_location&.first == path }
  end

  kind = lambda do |value|
    next "time" if value.instance_of?(Time)
    next "zoned" if value.instance_of?(ActiveSupport::TimeWithZone)
    raise "Unexpected duration result #{value.class}"
  end
  units = %w[minute minutes hour hours day days].to_h do |name|
    one = 1.public_send(name)
    two = 2.public_send(name)
    check.holds("#{name} gives a Duration that grows with its number") do
      [one, two].all? { _1.instance_of?(ActiveSupport::Duration) } && two.value == 2 * one.value
    end
    [name, one.value]
  end

  origin = Time.utc(2025, 1, 1)
  references = [origin, origin.in_time_zone("UTC")]
  margin = 2.minutes
  # With no reference the answer follows Time.zone, so each case runs with
  # no zone and with one.
  zones = [nil, "UTC"]
  explicit = references.map do |reference|
    result = margin.ago(reference)
    check.holds("ago with a reference subtracts the seconds") { result.to_i == origin.to_i - 120 }
    kind.call(result)
  end
  implicit = zones.map do |name|
    Time.use_zone(name) do
      before = Time.current
      result = margin.ago
      after = Time.current
      check.holds("ago with no reference subtracts from the current time") { (before.to_r - 120..after.to_r - 120).cover?(result.to_r) }
      kind.call(result)
    end
  end
  later = {
    explicit: references.map do |reference|
      result = margin.from_now(reference)
      check.holds("from_now and since with a reference add the seconds") { result.to_i == origin.to_i + 120 && margin.since(reference) == result }
      kind.call(result)
    end,
    implicit: zones.map do |name|
      Time.use_zone(name) do
        before = Time.current
        result = margin.from_now
        after = Time.current
        check.holds("from_now with no reference adds to the current time") { (before.to_r + 120..after.to_r + 120).cover?(result.to_r) }
        kind.call(result)
      end
    end
  }
  %i[ago from_now].each do |name|
    check.holds("#{name} refuses a string reference") do
      margin.public_send(name, "today")
      false
    rescue ArgumentError
      true
    end
  end

  check.saw(units:, explicit:, implicit:, later:)
end

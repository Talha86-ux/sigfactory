# frozen_string_literal: true

# Exercise only the locked Rails dependency in the fixture bundle.
require "active_support/all"
require "digest"
require "json"

module DurationConformance
  def self.run(plan)
    return plan if plan["unresolved"]
    gem = Gem.loaded_specs.fetch("activesupport")
    matched = plan.fetch("sources").all? do |path, row|
      gem.full_name == row.fetch("gem") &&
        Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    return { unresolved: "loaded duration sources differ from the locked archives" } unless matched

    numeric, duration, time, zone = %w[core_ext/numeric/time.rb duration.rb core_ext/time/calculations.rb time_with_zone.rb]
      .map { File.join(gem.full_gem_path, "lib/active_support", _1) }
    active = [[1.method(:minute), numeric], [1.method(:minutes), numeric], [1.method(:hour), numeric],
      [1.method(:hours), numeric], [1.method(:day), numeric], [1.method(:days), numeric],
      [ActiveSupport::Duration.instance_method(:ago), duration],
      [ActiveSupport::Duration.instance_method(:since), duration], [ActiveSupport::Duration.instance_method(:from_now), duration],
      [Time.method(:current), time], [Time.instance_method(:since), time],
      [ActiveSupport::TimeWithZone.instance_method(:since), zone]]
    raise "Different active duration methods" unless active.all? { |method, path| method.source_location&.first == path }
    units = %w[minute minutes hour hours day days].to_h do |name|
      one = 1.public_send(name)
      two = 2.public_send(name)
      raise "Unexpected duration constructor" unless [one, two].all? { _1.instance_of?(ActiveSupport::Duration) } &&
        two.value == 2 * one.value
      [name, one.value]
    end
    origin = Time.utc(2025, 1, 1)
    margin = 2.minutes
    explicit = [origin, origin.in_time_zone("UTC")].map do |reference|
      result = margin.ago(reference)
      raise "Unexpected explicit duration subtraction" unless result.to_i == origin.to_i - 120
      kind(result)
    end
    implicit = [nil, "UTC"].map do |name|
      Time.use_zone(name) do
        before = Time.current
        result = margin.ago
        after = Time.current
        raise "Unexpected implicit duration subtraction" unless (before.to_r - 120..after.to_r - 120).cover?(result.to_r)
        kind(result)
      end
    end
    later = { "explicit" => [origin, origin.in_time_zone("UTC")].map do |reference|
      result = margin.from_now(reference)
      raise "Unexpected explicit duration addition" unless result.to_i == origin.to_i + 120 && margin.since(reference) == result
      kind(result)
    end, "implicit" => [nil, "UTC"].map do |name|
      Time.use_zone(name) do
        before = Time.current
        result = margin.from_now
        after = Time.current
        raise "Unexpected implicit duration addition" unless (before.to_r + 120..after.to_r + 120).cover?(result.to_r)
        kind(result)
      end
    end }
    %i[ago from_now].each do |name|
      margin.public_send(name, "today")
    rescue ArgumentError
      next
    else
      raise "Expected #{name} to reject a string reference"
    end
    plan.merge(units:, explicit:, implicit:, later:)
  end

  def self.kind(value)
    return "time" if value.instance_of?(Time)
    return "zoned" if value.instance_of?(ActiveSupport::TimeWithZone)
    raise "Unexpected duration result #{value.class}"
  end
end

puts JSON.pretty_generate(DurationConformance.run(JSON.parse(File.binread(ARGV.fetch(0))))) if $PROGRAM_NAME == __FILE__

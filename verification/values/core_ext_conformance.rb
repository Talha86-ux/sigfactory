# frozen_string_literal: true

# Observe the locked core extensions on the values the archived methods name.
require "active_support/all"
require "digest"
require "json"

module CoreExtConformance
  def self.run(plan)
    return plan if plan["unresolved"]
    gem = Gem.loaded_specs.fetch("activesupport")
    matched = plan.fetch("sources").all? do |path, row|
      gem.full_name == row.fetch("gem") &&
        Digest::SHA256.file(File.join(gem.full_gem_path, path)).hexdigest == row.fetch("sha256")
    end
    return { unresolved: "loaded core extension sources differ from the locked archives" } unless matched

    blank = {
      "nil" => nil, "false" => false, "true" => true, "empty_string" => "", "spaces" => " \t", "text" => "x",
      "zero" => 0, "time" => Time.utc(2025, 1, 1), "zoned" => Time.utc(2025, 1, 1).in_time_zone("UTC"),
      "empty_array" => [], "filled_array" => [1]
    }.transform_values(&:blank?)
    present_negates = blank.keys.all? do |name|
      value = case name
              when "nil" then nil
              when "false" then false
              when "true" then true
              when "empty_string" then ""
              when "spaces" then " \t"
              when "text" then "x"
              when "zero" then 0
              when "time" then Time.utc(2025, 1, 1)
              when "zoned" then Time.utc(2025, 1, 1).in_time_zone("UTC")
              when "empty_array" then []
              when "filled_array" then [1]
              end
      value.present? == !value.blank?
    end
    # A plain object has no empty?, so it is never blank: Object's own
    # blank? and present? run, as they do for an app's own classes.
    plain = Object.new
    raise "A plain object was blank" unless plain.blank? == false && plain.present? == true
    zoned = Time.utc(2025, 1, 1).in_time_zone("UTC")
    safe = "<b>".html_safe
    html_safe_argument = raises?(ArgumentError) { "<b>".html_safe(1) }
    sentence = { "empty" => [].to_sentence, "one" => ["a"].to_sentence, "two" => ["a", "b"].to_sentence }
    sentence_argument = raises?(ArgumentError, NoMethodError, TypeError) { ["a"].to_sentence(1) }
    zone_unset = Time.zone.nil? ? "nil" : Time.zone.class.name
    Time.zone = "UTC"
    zone_set = Time.zone.class.name
    zone_argument = raises?(ArgumentError) { Time.zone(1) }
    calendar = { "time_midnight" => Time.utc(2025, 1, 1, 5).beginning_of_day, "zoned_midnight" => zoned.beginning_of_day,
      "time_change" => Time.utc(2025, 1, 1).change(year: 2000, day: 2), "zoned_change" => zoned.change(year: 2000, day: 2),
      "time_change_hash" => Time.utc(2025, 1, 1).change({ hour: 3 }), "zoned_change_hash" => zoned.change({ hour: 3 }) }
    raise "Unexpected midnight" unless calendar.fetch("time_midnight").hour.zero? && calendar.fetch("zoned_midnight").hour.zero?
    calendar = calendar.transform_values { _1.class.name }
    plurals = { "one" => "Doc".pluralize(1), "two" => "Doc".pluralize(2), "none" => "Doc".pluralize,
      "locale" => "Doc".pluralize(:en), "safe" => "Doc".html_safe.pluralize(2) }
    plural_strings = plurals.values.all? { _1.is_a?(String) }
    holder = Class.new { delegate :size, :empty?, to: :to_s }
    delegated = Class.new.class_eval { delegate :size, :length, to: :to_s }
    early = Time.utc(2020, 1, 1)
    compare = { "time" => [early < zoned, early > zoned], "zoned" => [zoned < early, zoned > early] }
    plan.merge(compare:, compare_owner: zoned.method(:<).owner.name, blank:, present_negates:, zoned_blank_owner: zoned.method(:blank?).owner.name,
      html_safe: safe.class.name, html_safe_argument:, sentence:, sentence_argument:,
      zone_unset:, zone_set:, zone_argument:, calendar:, plural: plurals, plural_strings:,
      delegate: delegated.map { _1.class.name }, delegate_owner: holder.method(:delegate).owner.name)
  ensure
    Time.zone = nil if defined?(Time.zone) && Time.respond_to?(:zone=)
  end

  def self.raises?(*types)
    yield
    false
  rescue *types
    true
  end
end

puts JSON.pretty_generate(CoreExtConformance.run(JSON.parse(File.binread(ARGV.fetch(0))))) if $PROGRAM_NAME == __FILE__

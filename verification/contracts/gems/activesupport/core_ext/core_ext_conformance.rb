# frozen_string_literal: true

# Runs the core extensions on the bundle's own Active Support, and hands
# the contract what it saw: what blank? gives for each kind of value, the
# class of html_safe, to_sentence, Time.zone, the calendar helpers,
# pluralize, and delegate, how a TimeWithZone compares, and the class of
# each call of a time that the signatures type. It checks here
# that each method refuses an argument the signatures do not take. It
# loads Active Support alone, and no application.

require_relative "../../../conformance"

Contracts::Conformance.run("core_ext", application: false, plan: :required) do |check|
  require "active_support/all"

  raises = lambda do |*types, &call|
    call.call
    false
  rescue *types
    true
  end

  values = {
    "nil" => nil, "false" => false, "true" => true, "empty_string" => "", "spaces" => " \t", "text" => "x",
    "zero" => 0, "time" => Time.utc(2025, 1, 1), "zoned" => Time.utc(2025, 1, 1).in_time_zone("UTC"),
    "empty_array" => [], "filled_array" => [1]
  }
  blank = check.observing { values.transform_values(&:blank?) }
  check.holds("present? is the negation of blank? for each value") { values.values.all? { _1.present? == !_1.blank? } }
  # A plain object has no empty?, so it is never blank: Object's own
  # blank? and present? run, as they do for an application's own classes.
  check.holds("a plain object is not blank") do
    plain = Object.new
    plain.blank? == false && plain.present? == true
  end
  zoned = values.fetch("zoned")

  safe = check.observing { "<b>".html_safe }
  check.holds("html_safe takes no argument") { raises.call(ArgumentError) { "<b>".html_safe(1) } }
  sentence = check.observing { { "empty" => [].to_sentence, "one" => ["a"].to_sentence, "two" => ["a", "b"].to_sentence } }
  check.holds("to_sentence refuses an argument that is no hash") do
    raises.call(ArgumentError, NoMethodError, TypeError) { ["a"].to_sentence(1) }
  end

  zone_unset, zone_set = begin
    unset = Time.zone.nil? ? "nil" : Time.zone.class.name
    Time.zone = "UTC"
    check.holds("Time.zone takes no argument") { raises.call(ArgumentError) { Time.zone(1) } }
    [unset, Time.zone.class.name]
  ensure
    Time.zone = nil
  end

  calendar = check.observing do
    { "time_midnight" => Time.utc(2025, 1, 1, 5).beginning_of_day, "zoned_midnight" => zoned.beginning_of_day,
      "time_change" => Time.utc(2025, 1, 1).change(year: 2000, day: 2), "zoned_change" => zoned.change(year: 2000, day: 2),
      "time_change_hash" => Time.utc(2025, 1, 1).change({ hour: 3 }), "zoned_change_hash" => zoned.change({ hour: 3 }) }
  end
  check.holds("beginning_of_day gives midnight") { calendar.fetch("time_midnight").hour.zero? && calendar.fetch("zoned_midnight").hour.zero? }

  plural = check.observing do
    { "one" => "Doc".pluralize(1), "two" => "Doc".pluralize(2), "none" => "Doc".pluralize,
      "locale" => "Doc".pluralize(:en), "safe" => "Doc".html_safe.pluralize(2) }
  end
  check.holds("pluralize gives a String") { plural.values.all? { _1.is_a?(String) } }

  holder = Class.new { delegate :size, :empty?, to: :to_s }
  delegated = check.observing { Class.new.class_eval { delegate :size, :length, to: :to_s } }
  early = Time.utc(2020, 1, 1)
  compare = check.observing do
    { "time" => [early < zoned, early > zoned, early <= zoned, early >= zoned], "zoned" => [zoned < early, zoned > early] }
  end

  # 2025-01-06 is a Monday and 2025-01-01 a Wednesday.
  monday = Time.utc(2025, 1, 6).in_time_zone("UTC")
  later = Time.utc(2030, 1, 1)
  calls = check.observing do
    { "httpdate" => zoned.httpdate.class.name, "strftime" => zoned.strftime("%Y %Z").class.name, "month" => zoned.month.class.name, "day" => zoned.day.class.name,
      "monday" => [monday.monday?, zoned.monday?],
      "between" => [zoned.between?(early, later), zoned.between?(later, monday)],
      "zoned_minus_time" => (zoned - early).class.name, "zoned_minus_zoned" => (zoned - monday).class.name,
      "time_minus_zoned" => (later - zoned).class.name }
  end
  check.holds("the readers and httpdate take no argument") do
    %i[httpdate month day monday?].all? { |name| raises.call(ArgumentError) { zoned.public_send(name, 1) } }
  end
  check.holds("strftime takes a format String") { raises.call(NoMethodError) { zoned.strftime(1) } }
  check.holds("between? takes two times") { raises.call(ArgumentError) { zoned.between?(early) } }

  called = check.observing do
    { "remove" => "a-b".remove("-", /b/).class.name, "parameterize" => "A B".parameterize(separator: "_").class.name,
      "starts_with" => ["ab".starts_with?("a"), "ab".starts_with?("b")], "ends_with" => ["ab".ends_with?("b"), "ab".ends_with?("a")],
      "megabytes" => 5.megabytes.class.name, "compact_blank" => { a: 1, b: nil, c: "" }.compact_blank.class.name,
      "try" => ["x".try(:size), nil.try(:size), "x".try(:no_such_method)], "tryable" => Object.include?(ActiveSupport::Tryable) }
  end
  check.holds("compact_blank keeps the values that are not blank") { { a: 1, b: nil, c: "" }.compact_blank == { a: 1 } }
  check.holds("remove refuses an argument that is no pattern") { raises.call(TypeError) { "a".remove(1) } }

  check.saw(blank:, zoned_blank_owner: zoned.method(:blank?).owner.name,
    html_safe: safe.class.name, sentence:, zone_unset:, zone_set:,
    calendar: calendar.transform_values { _1.class.name }, plural:,
    compare:, compare_owner: zoned.method(:<).owner.name, time_compare: [early.method(:<).owner.name, early.method(:<=>).original_name.to_s], zoned: calls, called:,
    delegate: delegated.map { _1.class.name }, delegate_owner: holder.method(:delegate).owner.name)
end

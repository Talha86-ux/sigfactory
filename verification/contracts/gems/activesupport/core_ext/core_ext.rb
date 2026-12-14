# frozen_string_literal: true

# The contract of the Active Support methods that are mixed into core
# classes: blank? and present? give bool, html_safe gives a SafeBuffer,
# the to_sentence with no argument gives a String, and the time and string
# helpers keep their receiver's class. README.md beside this file says what
# it stands on.
#
# Boundary: this file reads the locked source, the signatures so far, and
# what the conformance saw, and writes signatures. It loads no gem of the
# application; core_ext_conformance.rb does.

require_relative "../../../contract"
require_relative "../../../../dependencies/dependency_composition"

module Contracts
  class CoreExt < Contract
    about "Core extensions of Active Support: blank? and present? give bool, html_safe a SafeBuffer, to_sentence a String, " \
      "and beginning_of_day, change, pluralize, delegate, and the comparisons of a TimeWithZone keep to their classes."
    # Where the chain declared it, after the durations.
    after "duration"

    stands_on "activesupport",
      "lib/active_support/all.rb" => ['require "active_support/core_ext"'],
      "lib/active_support/rails.rb" => ['require "active_support/core_ext/object/blank"'],
      "lib/active_support/core_ext/object/blank.rb" => [
        "respond_to?(:empty?) ? !!empty? : false", "def present?", "!blank?"
      ],
      "lib/active_support/core_ext/string/output_safety.rb" => [
        "class SafeBuffer < String", "def html_safe", "ActiveSupport::SafeBuffer.new(self)"
      ],
      "lib/active_support/core_ext/array/conversions.rb" => ["def to_sentence(options = {})"],
      "lib/active_support/core_ext/time/zones.rb" => [
        "def zone", "::ActiveSupport::IsolatedExecutionState[:time_zone] || zone_default"
      ],
      "lib/active_support/time_with_zone.rb" => [
        "# An instance of ActiveSupport::TimeWithZone is never blank", "def blank?",
        "def change(options)", "new_time = time.change(options)", "def method_missing(...)",
        "wrap_with_time_zone time.__send__(...)", ["include Comparable, DateAndTime::Compatibility", "include Comparable"], "def <=>(other)",
        "utc <=> other"
      ],
      "lib/active_support/core_ext/string/inflections.rb" => [
        "def pluralize(count = nil, locale = :en)", "dup", "ActiveSupport::Inflector.pluralize(self, locale)"
      ],
      "lib/active_support/core_ext/module/delegation.rb" => [
        "def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"
      ],
      "lib/active_support/core_ext/time/calculations.rb" => ["def change(options)", "def beginning_of_day", "change(hour: 0)"]
    # It runs each method on the bundle's own Active Support.
    observed_by "core_ext_conformance"

    # What blank? gives for each value the conformance tries.
    BLANK = { "nil" => true, "false" => true, "true" => false, "empty_string" => true, "spaces" => true,
      "text" => false, "zero" => false, "time" => false, "zoned" => false, "empty_array" => true,
      "filled_array" => false }.freeze
    SENTENCE = { "empty" => "", "one" => "a", "two" => "a and b" }.freeze
    # The class each call gives, for a Time and a TimeWithZone receiver.
    CALENDAR = { "time_midnight" => "Time", "zoned_midnight" => "ActiveSupport::TimeWithZone",
      "time_change" => "Time", "zoned_change" => "ActiveSupport::TimeWithZone",
      "time_change_hash" => "Time", "zoned_change_hash" => "ActiveSupport::TimeWithZone" }.freeze
    PLURAL = { "one" => "Doc", "two" => "Docs", "none" => "Docs", "locale" => "Docs", "safe" => "Docs" }.freeze
    # What the gems must show before the signatures say it.
    SEEN = { "blank" => BLANK, "zoned_blank_owner" => "ActiveSupport::TimeWithZone",
      "html_safe" => "ActiveSupport::SafeBuffer", "sentence" => SENTENCE,
      "zone_unset" => "nil", "zone_set" => "ActiveSupport::TimeZone", "calendar" => CALENDAR, "plural" => PLURAL,
      "compare" => { "time" => [true, false], "zoned" => [false, true] }, "compare_owner" => "Comparable",
      "delegate" => %w[Symbol Symbol], "delegate_owner" => "Module" }.freeze

    def self.write(page)
      seen = page.observed
      differing = SEEN.keys.reject { seen.fetch(_1) == SEEN.fetch(_1) }
      raise "Different core extension observations: #{differing.join(', ')}" unless differing.empty?
      before = page.text
      methods = DependencyComposition.methods(DependencyComposition.declarations(before))
      page.rewrite { relations(_1) }
      # Builtins inherit Object, so one declaration covers String, Integer,
      # Float, Time, and nil. TimeWithZone is declared here without that
      # superclass, and a relation interface is not an Object either.
      page.add(reopen(methods, "::Object", ["def blank?: () -> bool"]))
      page.add(reopen(methods, "::Object", ["def present?: () -> bool"]))
      page.add(reopen(methods, "::ActiveSupport::TimeWithZone", ["def blank?: () -> bool"]))
      page.add(reopen(methods, "::ActiveSupport::TimeWithZone", ["def present?: () -> bool"]))
      page.add("module ::ActiveRecord\nend\n") unless before.include?("module ::ActiveRecord")
      page.add(reopen(methods, "::ActiveRecord::Base", ["def blank?: () -> bool"]))
      page.add(reopen(methods, "::ActiveRecord::Base", ["def present?: () -> bool"]))
      unless before.include?("class ::ActiveSupport::SafeBuffer")
        page.add("module ::ActiveSupport\nend\n") unless before.include?("module ::ActiveSupport")
        page.add("class ::ActiveSupport::SafeBuffer < ::String\nend\n")
      end
      page.add(reopen(methods, "::String", ["def html_safe: () -> ::ActiveSupport::SafeBuffer"]))
      page.add(reopen(methods, "::Array", ["def to_sentence: (?::Hash[::Symbol, untyped]) -> ::String"],
        header: "class ::Array[unchecked out E]"))
      # The reader gives whatever zone_default holds, and that accessor is open.
      page.add(methods.key?(["::Time", :singleton, "zone"]) ? "" : "class ::Time\n  def self.zone: () -> untyped\nend\n")
      # A count is compared with 1 and a locale is handed to I18n, so both
      # stay open; the result is always a String.
      page.add(reopen(methods, "::String", ["def pluralize: (?untyped count, ?untyped locale) -> ::String"]))
      page.add(reopen(methods, "::Module", ["def delegate: (*untyped, ?to: untyped, ?prefix: untyped, ?allow_nil: untyped, " \
        "?private: untyped) -> ::Array[::Symbol]"]))
      %w[::Time ::ActiveSupport::TimeWithZone].each do |owner|
        page.add(reopen(methods, owner, ["def beginning_of_day: () -> #{owner}"]))
        # Options are read by key, so their values stay open.
        page.add(reopen(methods, owner, ["def change: (**untyped) -> #{owner}", "          | (::Hash[::Symbol, untyped]) -> #{owner}"]))
      end
      # Comparable answers these through TimeWithZone#<=>, which compares the
      # UTC instant with a Time or another TimeWithZone.
      %w[< <= > >=].each do |operator|
        page.add(reopen(methods, "::ActiveSupport::TimeWithZone",
          ["def #{operator}: (::Time | ::ActiveSupport::TimeWithZone) -> bool"]))
      end
      page.note(observations: seen)
    end

    # A class that declares the method already keeps its own declaration.
    def self.reopen(methods, owner, lines, header: nil)
      name = lines.first[/def (\w+\??):/, 1]
      return "" if name && methods.key?([owner, :instance, name])
      "#{header || "class #{owner}"}\n#{lines.map { "  #{_1}\n" }.join}end\n"
    end

    # A query interface stands for a relation. blank? is Object's, so the
    # relation list that drops Object's methods never receives it.
    def self.relations(signature)
      signature.gsub(/^interface (::.+)\n/) do
        header = Regexp.last_match(0)
        name = Regexp.last_match(1)
        next header if signature.include?("interface #{name}\n  def blank?:")
        "#{header}  def blank?: () -> bool\n  def present?: () -> bool\n"
      end
    end

    EITHER = "::Time | ::ActiveSupport::TimeWithZone"
    ZONED = "::ActiveSupport::TimeWithZone"
    EXTRA = "Ruby::UnexpectedPositionalArgument"

    def self.examples(probe, _report)
      probe.accepts "value.blank?", value: "::String", as: "bool"
      probe.accepts "value.blank?", value: "::String?", as: "bool"
      probe.accepts "value.blank?", value: "::Time", as: "bool"
      probe.accepts "value.blank?", value: ZONED, as: "bool"
      probe.accepts "value.present?", value: "::Integer", as: "bool"
      probe.accepts "value.html_safe", value: "::String", as: "::ActiveSupport::SafeBuffer"
      probe.accepts "value.to_sentence", value: "::Array[::String]", as: "::String"
      probe.accepts "Time.zone", as: "untyped"
      probe.refuses "value.blank?(1)", value: "::String", as: "bool", because: EXTRA
      probe.refuses "value.html_safe(1)", value: "::String", as: "::ActiveSupport::SafeBuffer", because: EXTRA
      probe.refuses "Time.zone(1)", as: "untyped", because: EXTRA
      probe.accepts '"Doc".pluralize(count)', count: "::Integer", as: "::String"
      probe.accepts "time.beginning_of_day", time: EITHER, as: EITHER
      probe.accepts "time.change(year: 2000, day: 1)", time: "::Time", as: "::Time"
      probe.accepts "time.change({ hour: 0 })", time: ZONED, as: ZONED
      probe.refuses '"Doc".pluralize(1, :en, 2)', as: "::String", because: EXTRA
      probe.refuses "time.beginning_of_day", time: ZONED, as: "::Time"
      probe.refuses "time.change(2000)", time: "::Time", as: "::Time", because: "Ruby::ArgumentTypeMismatch"
      probe.accepts "time < other", time: EITHER, other: "::Time", as: "bool"
    end

    # The constructors of the Lean model, by the names the conformance uses.
    VALUES = { "nil" => "nil", "false" => "falseValue", "true" => "trueValue", "empty_string" => "emptyString",
      "spaces" => "spaces", "text" => "text", "zero" => "zero", "time" => "time", "zoned" => "zoned",
      "empty_array" => "emptyArray", "filled_array" => "filledArray" }.freeze

    def self.certify(lean, report, _signatures)
      blank = report.fetch("observations").fetch("blank")
      rows = blank.map do |name, value|
        raise "blank? gave #{value.inspect} for #{name}" unless [true, false].include?(value)
        lean.tuple(lean.tag(VALUES.fetch(name)), value)
      end
      lean.decide "checkTable", lean.list(rows), about: "What blank? gave for each value, as the conformance saw it."
    end
  end
end

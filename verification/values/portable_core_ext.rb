# frozen_string_literal: true

# Active Support methods mixed into core classes: blank? and present? return
# bool, html_safe returns a SafeBuffer, and the zero-argument to_sentence
# returns a String. Time.zone stays untyped: its reader returns whatever
# zone_default holds, and that accessor is open.
require_relative "../dependencies/dependency_composition"
require_relative "../web/portable_parameters"

module PortableCoreExt
  OBSERVED_BY = %w[core_ext_conformance].freeze
  SOURCES = { "activesupport" => {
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
  } }.freeze
  # The class each call returns, for a Time and a TimeWithZone receiver.
  CALENDAR = { "time_midnight" => "Time", "zoned_midnight" => "ActiveSupport::TimeWithZone",
    "time_change" => "Time", "zoned_change" => "ActiveSupport::TimeWithZone",
    "time_change_hash" => "Time", "zoned_change_hash" => "ActiveSupport::TimeWithZone" }.freeze
  PLURAL = { "one" => "Doc", "two" => "Docs", "none" => "Docs", "locale" => "Docs", "safe" => "Docs" }.freeze
  BLANK = { "nil" => true, "false" => true, "true" => false, "empty_string" => true, "spaces" => true,
    "text" => false, "zero" => false, "time" => false, "zoned" => false, "empty_array" => true,
    "filled_array" => false }.freeze
  SENTENCE = { "empty" => "", "one" => "a", "two" => "a and b" }.freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: SOURCES)
    return { unresolved: "missing matching Active Support core extensions" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources: }
  end

  def self.render(signature, conformance_path, lock, cache)
    return [signature, { unresolved: "no core extension conformance" }] unless File.file?(conformance_path)
    conformance = JSON.parse(File.binread(conformance_path))
    return [signature, conformance.transform_keys(&:to_sym)] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different core extension sources" unless conformance.slice("lock", "sources") == expected
    raise "Different blank observations" unless conformance.fetch("blank") == BLANK && conformance.fetch("present_negates") == true &&
      conformance.fetch("zoned_blank_owner") == "ActiveSupport::TimeWithZone"
    raise "Different html_safe observations" unless conformance.fetch("html_safe") == "ActiveSupport::SafeBuffer" &&
      conformance.fetch("html_safe_argument") == true
    raise "Different to_sentence observations" unless conformance.fetch("sentence") == SENTENCE && conformance.fetch("sentence_argument") == true
    raise "Different Time.zone observations" unless conformance.fetch("zone_unset") == "nil" &&
      conformance.fetch("zone_set") == "ActiveSupport::TimeZone" && conformance.fetch("zone_argument") == true
    raise "Different calendar observations" unless conformance.fetch("calendar") == CALENDAR
    raise "Different pluralize observations" unless conformance.fetch("plural") == PLURAL && conformance.fetch("plural_strings") == true
    raise "Different comparison observations" unless conformance.fetch("compare") == { "time" => [true, false], "zoned" => [false, true] } &&
      conformance.fetch("compare_owner") == "Comparable"
    raise "Different delegate observations" unless conformance.fetch("delegate") == %w[Symbol Symbol] &&
      conformance.fetch("delegate_owner") == "Module"
    extension = declare(signature)
    [extension, { observations: conformance, probes: probe(extension), certificate: certificate(conformance.fetch("blank")) }]
  end

  def self.declare(signature)
    methods = DependencyComposition.methods(DependencyComposition.declarations(signature))
    text = relations(signature)
    # Builtins inherit Object, so one declaration covers String, Integer,
    # Float, Time, and nil. TimeWithZone is declared here without that
    # superclass, and a relation interface is not an Object either.
    text << reopen(methods, "::Object", ["def blank?: () -> bool"])
    text << reopen(methods, "::Object", ["def present?: () -> bool"])
    text << reopen(methods, "::ActiveSupport::TimeWithZone", ["def blank?: () -> bool"])
    text << reopen(methods, "::ActiveSupport::TimeWithZone", ["def present?: () -> bool"])
    text << "module ::ActiveRecord\nend\n" unless signature.include?("module ::ActiveRecord")
    text << reopen(methods, "::ActiveRecord::Base", ["def blank?: () -> bool"])
    text << reopen(methods, "::ActiveRecord::Base", ["def present?: () -> bool"])
    unless signature.include?("class ::ActiveSupport::SafeBuffer")
      text << "module ::ActiveSupport\nend\n" unless signature.include?("module ::ActiveSupport")
      text << "class ::ActiveSupport::SafeBuffer < ::String\nend\n"
    end
    text << reopen(methods, "::String", ["def html_safe: () -> ::ActiveSupport::SafeBuffer"])
    text << reopen(methods, "::Array", ["def to_sentence: (?::Hash[::Symbol, untyped]) -> ::String"],
      header: "class ::Array[unchecked out E]")
    text << singleton(methods, "::Time", "zone", "() -> untyped")
    # A count is compared with 1 and a locale is handed to I18n, so both
    # stay open; the result is always a String.
    text << reopen(methods, "::String", ["def pluralize: (?untyped count, ?untyped locale) -> ::String"])
    text << reopen(methods, "::Module", ["def delegate: (*untyped, ?to: untyped, ?prefix: untyped, ?allow_nil: untyped, " \
      "?private: untyped) -> ::Array[::Symbol]"])
    { "::Time" => "::Time", "::ActiveSupport::TimeWithZone" => "::ActiveSupport::TimeWithZone" }.each do |owner, result|
      text << reopen(methods, owner, ["def beginning_of_day: () -> #{result}"])
      # Options are read by key, so their values stay open.
      text << reopen(methods, owner, ["def change: (**untyped) -> #{result}", "          | (::Hash[::Symbol, untyped]) -> #{result}"])
    end
    # Comparable answers these through TimeWithZone#<=>, which compares the
    # UTC instant with a Time or another TimeWithZone.
    %w[< <= > >=].each do |operator|
      text << reopen(methods, "::ActiveSupport::TimeWithZone",
        ["def #{operator}: (::Time | ::ActiveSupport::TimeWithZone) -> bool"])
    end
    text
  end

  def self.reopen(methods, owner, lines, header: nil)
    name = lines.first[/def (\w+\??):/, 1]
    return "" if name && methods.key?([owner, :instance, name])
    "#{header || "class #{owner}"}\n#{lines.map { "  #{_1}\n" }.join}end\n"
  end

  def self.singleton(methods, owner, name, type)
    return "" if methods.key?([owner, :singleton, name])
    "class #{owner}\n  def self.#{name}: #{type}\nend\n"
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

  def self.probe(signature)
    ruby = <<~RUBY
      class CoreExtProbe
        def blank_text(value) = value.blank?
        def blank_nil(value) = value.blank?
        def blank_time(value) = value.blank?
        def blank_zoned(value) = value.blank?
        def present_zero(value) = value.present?
        def safe(value) = value.html_safe
        def sentence(value) = value.to_sentence
        def zone = Time.zone
        def bad_blank(value) = value.blank?(1)
        def bad_html(value) = value.html_safe(1)
        def bad_zone = Time.zone(1)
        def plural(count) = "Doc".pluralize(count)
        def midnight(time) = time.beginning_of_day
        def moved(time) = time.change(year: 2000, day: 1)
        def zoned_moved(time) = time.change({ hour: 0 })
        def bad_plural = "Doc".pluralize(1, :en, 2)
        def bad_midnight(time) = time.beginning_of_day
        def bad_change(time) = time.change(2000)
        def earlier(time, other) = time < other
      end
    RUBY
    rbs = <<~RBS
      class CoreExtProbe
        def blank_text: (::String) -> bool
        def blank_nil: (::String?) -> bool
        def blank_time: (::Time) -> bool
        def blank_zoned: (::ActiveSupport::TimeWithZone) -> bool
        def present_zero: (::Integer) -> bool
        def safe: (::String) -> ::ActiveSupport::SafeBuffer
        def sentence: (::Array[::String]) -> ::String
        def zone: () -> untyped
        def bad_blank: (::String) -> bool
        def bad_html: (::String) -> ::ActiveSupport::SafeBuffer
        def bad_zone: () -> untyped
        def plural: (::Integer) -> ::String
        def midnight: (::Time | ::ActiveSupport::TimeWithZone) -> (::Time | ::ActiveSupport::TimeWithZone)
        def moved: (::Time) -> ::Time
        def zoned_moved: (::ActiveSupport::TimeWithZone) -> ::ActiveSupport::TimeWithZone
        def bad_plural: () -> ::String
        def bad_midnight: (::ActiveSupport::TimeWithZone) -> ::Time
        def bad_change: (::Time) -> ::Time
        def earlier: (::Time | ::ActiveSupport::TimeWithZone, ::Time) -> bool
      end
    RBS
    diagnostics = Portable.measure({ "app/core_ext_probe.rb" => ruby }, signature + rbs).fetch(:diagnostics)
    expected = [[10, "Ruby::UnexpectedPositionalArgument"], [11, "Ruby::UnexpectedPositionalArgument"],
      [12, "Ruby::UnexpectedPositionalArgument"], [17, "Ruby::UnexpectedPositionalArgument"],
      [18, "Ruby::MethodBodyTypeMismatch"], [19, "Ruby::ArgumentTypeMismatch"]]
    raise "Unexpected core extension diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 13, rejected: expected.size }
  end

  def self.certificate(blank)
    names = { "nil" => "nil", "false" => "falseValue", "true" => "trueValue", "empty_string" => "emptyString",
      "spaces" => "spaces", "text" => "text", "zero" => "zero", "time" => "time", "zoned" => "zoned",
      "empty_array" => "emptyArray", "filled_array" => "filledArray" }
    rows = blank.map { |name, value| "(.#{names.fetch(name)}, #{value})" }.join(", ")
    <<~LEAN
      import Blank
      open Sigfactory.Blank
      example : checkTable [#{rows}] = true := by decide
      example : afterBlankGuard .nil = none := guard_drops_nil
      example : afterBlankGuard .float = some .float := guard_keeps_float
      example : afterBlankGuard .zoned = some .zoned := guard_keeps_zoned
      example : htmlSafe .raw = .safe := html_safe_is_safe .raw
    LEAN
  end
end

if $PROGRAM_NAME == __FILE__
  require_relative "../dependencies/inventory"
  puts JSON.pretty_generate(PortableCoreExt.plan(File.binread(ARGV.fetch(0)), ARGV.fetch(1)))
end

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

require "prism"
require_relative "../../../contract"
require_relative "../../../class_body"
require_relative "../../../../dependencies/dependency_composition"

module Contracts
  class CoreExt < Contract
    about "Core extensions of Active Support: blank? and present? give bool, html_safe a SafeBuffer, to_sentence a String, " \
      "and beginning_of_day, change, pluralize, delegate, and the comparisons of a TimeWithZone keep to their classes, " \
      "as do its httpdate, strftime, month, day, monday?, between?, the difference of two times, and a Time compared with it; " \
      "remove, parameterize, starts_with?, ends_with?, megabytes, and compact_blank keep to their classes, and try is untyped."
    # Where the chain declared it, after the durations.
    after "duration"

    at_run_time "I18n support.array connectors", free: "Locale changes the separators in a sentence. The result is still a string."
    at_run_time "ActiveSupport::Inflector rules and locale", free: "Inflections and transliteration change the text returned by pluralize and parameterize."
    at_run_time "Numeric::MEGABYTE", assumed: "The byte multiplier stays an integer so integer multiplication keeps its type."
    at_run_time "ActiveSupport::IsolatedExecutionState[:time_zone] and Time.zone_default", assumed: "Each supplies a time zone or nil. A configured zone keeps the usual time zone protocol."
    at_run_time "time_zone, period, utc_offset and zone", free: "Offsets and local periods affect the instant. The wrapper still wraps a time and each time endpoint of a range."
    at_run_time "empty?, blank? and respond_to?", assumed: "The receiver keeps the usual truth tests and reports the public methods that try can call."
    at_run_time "ActiveSupport::Delegation and caller_locations", free: "The caller location affects the generated method source. The declaration does not predict that location."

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
      "lib/active_support/core_ext/string/inflections.rb" => [
        "def pluralize(count = nil, locale = :en)", "dup", "ActiveSupport::Inflector.pluralize(self, locale)",
        'def parameterize(separator: "-", preserve_case: false, locale: nil)',
        "ActiveSupport::Inflector.parameterize(self, separator: separator, preserve_case: preserve_case, locale: locale)"
      ],
      "lib/active_support/core_ext/string/filters.rb" => [
        "def remove(*patterns)", "dup.remove!(*patterns)", "def remove!(*patterns)", 'gsub! pattern, ""', "String#remove!: self"
      ],
      "lib/active_support/core_ext/numeric/bytes.rb" => ["def megabytes", "self * MEGABYTE"],
      "lib/active_support/core_ext/enumerable.rb" => ["def compact_blank # :nodoc:", "Hash#compact_blank: reject { |_k, v| v.blank? }"],
      "lib/active_support/core_ext/module/delegation.rb" => [
        "def delegate(*methods, to: nil, prefix: nil, allow_nil: nil, private: nil)"
      ]
    # A method that method_missing forwards gives a TimeWithZone for a time
    # and the value itself for anything else, such as the bool of monday?.
    # The readers that a string eval defines, such as month and day, are no
    # def that a marker can name, so the block reads the loop that defines them.
    stands_on "activesupport", "lib/active_support/time_with_zone.rb" => [
      "ActiveSupport::TimeWithZone#blank?: def blank?", "ActiveSupport::TimeWithZone#blank?: false",
      "def change(options)", "new_time = time.change(options)", "def method_missing(...)",
      "wrap_with_time_zone time.__send__(...)", ["include Comparable, DateAndTime::Compatibility", "include Comparable"], "def <=>(other)",
      "utc <=> other", "def httpdate", "utc.httpdate", "def between?(min, max)", "utc.between?(min, max)",
      "def -(other)", "if other.acts_like?(:time)", "getutc - other.getutc",
      "def strftime(format)", "getlocal(utc_offset).strftime(format)",
      "def wrap_with_time_zone(time)", "if time.acts_like?(:time)", "elsif time.is_a?(Range)"
    ] do |source|
      { zoned_readers: zoned_readers(Prism.parse(source).value) }
    end
    derives "the readers that ActiveSupport::TimeWithZone hands to its time, read from the locked loop that defines them"
    # Time#- is the last of two wrappers that the file puts in front of Ruby's
    # own, and Time#<=> runs one wrapper before Ruby's own. Comparable
    # answers < and the others through <=>. The block reads both orders from
    # the aliases.
    stands_on "activesupport", "lib/active_support/core_ext/time/calculations.rb" => [
      "def change(options)", "def beginning_of_day", "change(hour: 0)",
      "def minus_with_duration(other) # :nodoc:", "Time#minus_with_duration: if ActiveSupport::Duration === other", "minus_without_duration(other)",
      "def minus_with_coercion(other)", "other = other.comparable_time if other.respond_to?(:comparable_time)",
      "other.is_a?(DateTime) ? to_f - other.to_f : minus_without_coercion(other)",
      "def compare_with_coercion(other)", "if other.class == Time", "elsif other.is_a?(Time)",
      "if other.respond_to?(:comparable_time)", "compare_without_coercion(other.comparable_time)"
    ] do |source|
      tree = Prism.parse(source).value
      { time_minus: time_minus(tree), time_compare: time_compare(tree) }
    end
    derives "the methods that Time#- and Time#<=> run, read from the order of the locked aliases"
    # It runs each method on the bundle's own Active Support.
    # The two names of String are aliases in its class body, so the block
    # reads them.
    stands_on "activesupport", { "lib/active_support/core_ext/string/starts_ends_with.rb" => [] } do |source|
      { string_aliases: ClassBody.aliases(source, "String") }
    end
    # try of a value calls the named method only when the value answers it,
    # and try of nil gives nil: the result is the named method's, which
    # the signature does not know, so it stays untyped.
    stands_on "activesupport", "lib/active_support/core_ext/object/try.rb" => [
      "def try(*args, &block)", "ActiveSupport::Tryable#try: elsif respond_to?(args.first)",
      "ActiveSupport::Tryable#try: public_send(*args, &block)", "def try(*, &)", "NilClass#try: nil"
    ] do |source|
      { tryable: ClassBody.says?(source, "Object", :include, "ActiveSupport::Tryable") }
    end
    derives "that String#starts_with? and #ends_with? are aliases of start_with? and end_with?, read from the locked class body",
      "that Object includes ActiveSupport::Tryable, read from the locked class body"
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
    # What each call of a time gives: the class, or the bools for a time
    # that is a Monday and one that is not, or one inside and one outside.
    ZONED_CALLS = { "httpdate" => "String", "strftime" => "String", "month" => "Integer", "day" => "Integer", "monday" => [true, false],
      "between" => [true, false], "zoned_minus_time" => "Float", "zoned_minus_zoned" => "Float",
      "time_minus_zoned" => "Float" }.freeze
    # The readers that the contract types, of the ones the locked loop defines.
    READERS = %w[month day].freeze
    # What each call gives: the class, the answers for a match and a miss,
    # and what try gives for a method a value has, for nil, and for a
    # method the value lacks.
    CALLED = { "remove" => "String", "parameterize" => "String", "starts_with" => [true, false], "ends_with" => [true, false],
      "megabytes" => "Integer", "compact_blank" => "Hash", "try" => [1, nil, nil], "tryable" => true }.freeze
    # What the gems must show before the signatures say it.
    SEEN = { "blank" => BLANK, "zoned_blank_owner" => "ActiveSupport::TimeWithZone",
      "html_safe" => "ActiveSupport::SafeBuffer", "sentence" => SENTENCE,
      "zone_unset" => "nil", "zone_set" => "ActiveSupport::TimeZone", "calendar" => CALENDAR, "plural" => PLURAL,
      "compare" => { "time" => [true, false, true, false], "zoned" => [false, true] }, "compare_owner" => "Comparable",
      "time_compare" => %w[Comparable compare_with_coercion],
      "delegate" => %w[Symbol Symbol], "delegate_owner" => "Module", "zoned" => ZONED_CALLS, "called" => CALLED }.freeze

    def self.write(page)
      page.observed(**SEEN)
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
      zoned(page, methods)
      compared(page, methods)
      called(page, methods)
    end

    # The aliases of String that the contract types, each with the method it names.
    STRING_ALIASES = [%w[starts_with? start_with?], %w[ends_with? end_with?]].freeze

    # Methods that a String, an Integer, a Hash, and a value or nil answer.
    def self.called(page, methods)
      found = page.sources.values
      aliases = found.flat_map { _1.fetch(:string_aliases, []) }
      STRING_ALIASES.each { |pair| page.add("class ::String\n  alias #{pair.join(' ')}\nend\n") if aliases.include?(pair) }
      page.add(reopen(methods, "::String", ["def remove: (*(::String | ::Regexp)) -> ::String"]))
      # The options are handed on to the inflector, so they stay open.
      page.add(reopen(methods, "::String", ["def parameterize: (?separator: untyped, ?preserve_case: untyped, ?locale: untyped) -> ::String"]))
      page.add(reopen(methods, "::Integer", ["def megabytes: () -> ::Integer"]))
      page.add(reopen(methods, "::Hash", ["def compact_blank: () -> ::Hash[K, V]"], header: "class ::Hash[unchecked out K, unchecked out V]"))
      return unless found.any? { _1[:tryable] }
      page.add(reopen(methods, "::Object", ["def try: (*untyped) ?{ (*untyped) -> untyped } -> untyped"]))
      page.add(reopen(methods, "::NilClass", ["def try: (*untyped) ?{ (*untyped) -> untyped } -> nil"]))
    end

    # The methods of a TimeWithZone that hand the call to its UTC time or
    # its local time, and Time#- with a TimeWithZone, which the wrapper
    # turns into the UTC time first.
    def self.zoned(page, methods)
      found = page.sources.values
      readers = READERS & found.flat_map { _1.fetch(:zoned_readers, []) }
      # strftime puts the zone's name for %Z and hands the format to a Time.
      zoned = ["def httpdate: () -> ::String", "def strftime: (::String) -> ::String", "def monday?: () -> bool",
        "def between?: (::Time | ::ActiveSupport::TimeWithZone, ::Time | ::ActiveSupport::TimeWithZone) -> bool",
        "def -: (::Time | ::ActiveSupport::TimeWithZone) -> ::Float"] + readers.map { "def #{_1}: () -> ::Integer" }
      zoned.each { page.add(reopen(methods, "::ActiveSupport::TimeWithZone", [_1])) }
      return unless found.any? { _1[:time_minus] == MINUS }
      page.add(reopen(methods, "::Time", ["def -: (::Time | ::ActiveSupport::TimeWithZone) -> ::Float", "    | ..."]))
    end

    # A Time compared with a TimeWithZone: the wrapper of Time#<=> compares
    # with the UTC time of a TimeWithZone, which is_a?(Time) and answers
    # comparable_time.
    def self.compared(page, methods)
      return unless page.sources.values.any? { _1[:time_compare] == COMPARE }
      %w[< <= > >=].each do |operator|
        page.add(reopen(methods, "::Time", ["def #{operator}: (::Time | ::ActiveSupport::TimeWithZone) -> bool", "    | ..."]))
      end
    end

    # The methods that Time#- runs, outermost first, when the file puts them
    # in front of Ruby's own in this order.
    MINUS = %w[minus_with_coercion minus_with_duration].freeze

    # The methods that Time#<=> runs before Ruby's own.
    COMPARE = %w[compare_with_coercion].freeze

    # MINUS when Time#- runs MINUS and then Ruby's own; nil otherwise.
    def self.time_minus(tree)
      runs = time_aliases(tree)
      chain = [runs["-"], runs["minus_without_coercion"], runs["minus_without_duration"]]
      chain == MINUS + ["Time#-"] ? MINUS : nil
    end

    # COMPARE when Time#<=> runs COMPARE and then Ruby's own; nil otherwise.
    def self.time_compare(tree)
      runs = time_aliases(tree)
      [runs["<=>"], runs["compare_without_coercion"]] == COMPARE + ["Time#<=>"] ? COMPARE : nil
    end

    # Each alias_method in the body of class Time, in order, read as which
    # method each name runs, where Ruby's own - and <=> start as themselves.
    def self.time_aliases(tree)
      time = tree.statements.body.grep(Prism::ClassNode).find { _1.constant_path.slice == "Time" } or return {}
      runs = { "-" => "Time#-", "<=>" => "Time#<=>" }
      time.body&.body&.each do |node|
        next unless node.is_a?(Prism::CallNode) && node.name == :alias_method && !node.receiver
        names = node.arguments&.arguments || []
        next unless names.size == 2 && names.all?(Prism::SymbolNode)
        added, original = names.map(&:unescaped)
        runs[added] = runs.fetch(original, original)
      end
      runs
    end

    # The names of the loop in class TimeWithZone that defines each reader
    # as one call of the same name on its local time; [] without that loop.
    def self.zoned_readers(tree)
      found = []
      tree.breadth_first_search do |node|
        next false unless node.is_a?(Prism::CallNode) && node.name == :each && node.receiver.is_a?(Prism::ArrayNode)
        names = node.receiver.elements
        parameter = node.block&.parameters&.parameters&.requireds
        next false unless names.all?(Prism::StringNode) && parameter&.one?
        variable = parameter.first.name
        body = node.block.body&.body
        evaluated = body&.one? && body.first.is_a?(Prism::CallNode) && body.first.name == :class_eval &&
          body.first.arguments&.arguments&.first
        next false unless evaluated.is_a?(Prism::InterpolatedStringNode)
        lines = evaluated.parts.map(&:slice).join.lines.map { _1.sub(/\s+# .*/, "").strip }.reject(&:empty?)
        next false unless lines == ["def \#{#{variable}}", "time.\#{#{variable}}", "end"]
        found.concat(names.map(&:unescaped))
        false
      end
      found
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
      probe.accepts "time <= other && time > other", time: "::Time", other: ZONED, as: "bool"
      probe.refuses "time < other", time: "::Time", other: "::Integer", as: "bool", because: "Ruby::UnresolvedOverloading"
      probe.accepts "time.httpdate", time: ZONED, as: "::String"
      probe.accepts 'time.strftime("%Y %Z")', time: EITHER, as: "::String"
      probe.refuses "time.strftime(1)", time: ZONED, as: "::String", because: "Ruby::ArgumentTypeMismatch"
      probe.accepts "time.month + time.day", time: EITHER, as: "::Integer"
      probe.accepts "time.monday?", time: EITHER, as: "bool"
      probe.accepts "time.between?(first, last)", time: ZONED, first: "::Time", last: ZONED, as: "bool"
      probe.accepts "now - time", now: EITHER, time: EITHER, as: "::Float"
      probe.refuses "time.month", time: ZONED, as: "::String"
      probe.refuses "time.between?(other)", time: ZONED, other: "::Time", as: "bool", because: "Ruby::InsufficientPositionalArguments"
      probe.accepts 'text.starts_with?("a") && text.ends_with?("b")', text: "::String", as: "bool"
      probe.accepts "text.remove(/b/, \"c\")", text: "::String", as: "::String"
      probe.accepts 'text.parameterize(separator: "_")', text: "::String", as: "::String"
      probe.accepts "5.megabytes", as: "::Integer"
      probe.accepts "flags.compact_blank", flags: "::Hash[::Symbol, bool]", as: "::Hash[::Symbol, bool]"
      probe.accepts "value.try(:size)", value: "::String?", as: "untyped"
      probe.refuses "text.remove(1)", text: "::String", as: "::String", because: "Ruby::ArgumentTypeMismatch"
      probe.refuses "5.megabytes", as: "::String"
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

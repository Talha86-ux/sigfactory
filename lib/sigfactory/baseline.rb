# frozen_string_literal: true
# rbs_inline: enabled

require "json"
require_relative "diagnosis"

module Sigfactory
  # The shelf: the diagnostics an app has put aside, as
  # .sigfactory/baseline.json holds them, and what a run prints once they are
  # set aside. An entry is a path, a diagnostic id, a message, and how many
  # times the three occur together, with no line, so an edit above a
  # diagnostic leaves it on the shelf. A diagnostic sigfactory rewrote
  # names what a model does not have, so it never goes on the shelf and is
  # always printed. A read that can be nil before the record is saved is
  # the checker's own finding in the model's words, and code that an app
  # already has can hold many, so it goes on the shelf as the checker's
  # do. Pure: diagnostics in, the shelf or what to print out.
  Baseline = Data.define(
    :entries #: Array[Baseline::Entry]
  )

  class Baseline
    # The format of baseline.json. A change that an older sigfactory cannot
    # read raises it. Format 2 holds the untyped calls too; a format 1 file
    # would print every one of them as new.
    FORMAT = 2 #: Integer

    # The JSON is not a baseline this sigfactory can read.
    class Invalid < StandardError; end

    Entry = Data.define(
      :path, #: String
      :id, #: String
      :message, #: String
      :count #: Integer
    )

    # A run against the shelf: the diagnostics to print, in the order the
    # run gave them; how many the shelf hid; and how many the shelf holds
    # that the run did not have.
    Result = Data.define(
      :printed, #: Array[Diagnostic]
      :hidden, #: Integer
      :stale #: Integer
    )

    # Whether the shelf can hold the diagnostic.
    # @rbs diagnostic: Diagnostic
    #: (Diagnostic) -> bool
    def self.holds?(diagnostic) = diagnostic.kind.nil? || diagnostic.kind == Diagnosis::UNSAVED_READ

    # The shelf of every diagnostic it can hold.
    # @rbs diagnostics: Array[Diagnostic]
    #: (Array[Diagnostic]) -> Baseline
    def self.of(diagnostics)
      counts = diagnostics.select { holds?(_1) }.map { key(_1) }.tally
      sorted(counts.map { |(path, id, message), count| Entry.new(path: path, id: id, message: message, count: count) })
    end

    # @rbs text: String
    #: (String) -> Baseline
    def self.parse(text)
      data = JSON.parse(text)
      raise Invalid, "expected an object, got #{data.class}" unless data.is_a?(Hash)
      raise Invalid, "format #{data["sigfactory"].inspect}, but this sigfactory reads format #{FORMAT}" unless data["sigfactory"] == FORMAT

      list = data["diagnostics"]
      raise Invalid, "diagnostics: expected an array" unless list.is_a?(Array)

      sorted(list.each_with_index.map { |entry, index| entry_of(entry, "diagnostics[#{index}]") })
    rescue JSON::ParserError => e
      raise Invalid, "not JSON (#{e.message.lines.first&.strip})"
    end

    # @rbs value: untyped
    # @rbs at: String
    #: (untyped, String) -> Entry
    def self.entry_of(value, at)
      raise Invalid, "#{at}: expected an object" unless value.is_a?(Hash)

      strings = %w[path id message].to_h do |key|
        raise Invalid, "#{at}.#{key}: expected a string" unless value[key].is_a?(String)

        [key, value[key]]
      end
      count = value["count"]
      raise Invalid, "#{at}.count: expected a positive integer" unless count.is_a?(Integer) && count.positive?

      Entry.new(path: strings.fetch("path"), id: strings.fetch("id"), message: strings.fetch("message"), count: count)
    end

    # @rbs entries: Array[Entry]
    #: (Array[Entry]) -> Baseline
    def self.sorted(entries) = new(entries: entries.sort_by { [_1.path, _1.id, _1.message] })

    # What a diagnostic is on the shelf by. A line is not part of it.
    # @rbs diagnostic: Diagnostic
    #: (Diagnostic) -> [String, String, String]
    def self.key(diagnostic) = [diagnostic.path, diagnostic.id, diagnostic.message]

    # One entry per line, so a shelf that shrinks is a diff that removes lines.
    #: () -> String
    def to_json
      lines = entries.map { JSON.generate({ path: _1.path, id: _1.id, message: _1.message, count: _1.count }) }
      body = lines.empty? ? "[]" : "[\n    #{lines.join(",\n    ")}\n  ]"
      "{\n  \"sigfactory\": #{FORMAT},\n  \"diagnostics\": #{body}\n}\n"
    end

    #: () -> Integer
    def size = entries.sum(&:count)

    # Sets the shelf's diagnostics aside. When a path holds more of an entry
    # than its count, the last ones in the file are printed: an edit adds
    # them more often below what was there than above it. paths names the
    # files the run checked, or nil for all of them; an entry of a file the
    # run did not check is neither hidden nor stale, because the run cannot
    # know whether it still occurs.
    # @rbs diagnostics: Array[Diagnostic]
    # @rbs paths: Array[String]?
    #: (Array[Diagnostic], ?paths: Array[String]?) -> Result
    def apply(diagnostics, paths: nil)
      shelf = entries.select { paths.nil? || paths.include?(_1.path) }.to_h { [[_1.path, _1.id, _1.message], _1.count] }
      found = diagnostics.select { Baseline.holds?(_1) }.group_by { Baseline.key(_1) }
      hidden = {} #: Hash[Diagnostic, true]
      hidden.compare_by_identity
      found.each do |key, occurrences|
        occurrences.sort_by { [_1.line, _1.column] }.first(shelf.fetch(key, 0)).each { hidden[_1] = true }
      end
      stale = shelf.sum { |key, count| [count - found.fetch(key, []).size, 0].max }
      Result.new(printed: diagnostics.reject { hidden.key?(_1) }, hidden: hidden.size, stale: stale)
    end
  end
end

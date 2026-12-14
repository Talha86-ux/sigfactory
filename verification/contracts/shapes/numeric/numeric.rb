# frozen_string_literal: true

# The rule of parsed collections: where a helper maps its input through a
# numeric parser and compacts the result, the collection is an Array of
# Floats, and under a guard that it is not empty, its min, max, and mean
# are Floats. It writes no signature: it puts a type assertion (`#: T`)
# at the end of each such line in a copy of the checked file. README.md
# beside this file says what it stands on.
#
# Boundary: this file reads the application's checked files and the
# reports of the object and numeric parser contracts. It runs no code;
# the parser contract's conformance runs the methods it leans on.

require "prism"
require_relative "../../contract"
require_relative "../../../values/portable_numeric"

module Contracts
  class Numeric < Contract
    about "Where a helper maps its input through a numeric parser and compacts it, the collection is an Array of Floats, and under a nonempty guard its min, max, and mean are Floats."
    # The parsers come from the contract before it.
    after "numeric_parsers"

    # The parser contract's conformance runs compact, min, max, sum, and
    # size on Floats, an infinite one too.
    observed_by "numeric_parsers_conformance"
    assumes "ordinary Array#compact, min, max, sum, and size on Floats",
      "no write of the collection between the guard and the reads"

    def self.write(page)
      objects = page.report.dig(:contracts, :objects, :rows) || []
      parsers = page.wrote("numeric_parsers")&.fetch(:parsers) || []
      rows = []
      noted = Hash.new { |hash, path| hash[path] = [] }
      objects.each do |object|
        path = object[:path]
        own = parsers.select { _1[:owner] == object[:owner] }
        next if own.empty?
        source = page.checked.fetch(path)
        klass = PortableSchema.parse(source).grep(Prism::ClassNode).find { _1.constant_path.slice == object[:owner] }
        helper = klass.body.body.grep(Prism::DefNode).find { _1.name.to_s == object[:helper] }
        lines = source.lines
        own.flat_map { _1[:uses] }.each do |use|
          PortableNumeric.annotation_sites(helper, use).each do |statement, type, via|
            line = statement.location.end_line
            # A line that ends in more than the statement, a comment too,
            # or that took a note already, takes none.
            next if noted[path].include?(line) || !lines.fetch(line - 1).byteslice(statement.location.end_column..).strip.empty?
            page.annotate(path, line, "#: #{type}")
            noted[path] << line
            rows << { path:, line:, type:, via: }
          end
        end
      end
      page.note(collections: rows)
    end

    # The compacted collection of a parser's results is a list of Floats;
    # one of other results is not.
    def self.examples(probe, report)
      return if report.fetch("collections").empty?
      probe.accepts "v.compact", v: "::Array[::Float?]", as: "::Array[::Float]"
      probe.refuses "v.compact", v: "::Array[::String?]", as: "::Array[::Float]"
    end
  end
end

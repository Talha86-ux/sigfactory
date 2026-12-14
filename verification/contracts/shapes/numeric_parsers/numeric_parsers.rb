# frozen_string_literal: true

# The rule of numeric parsers: a private method that a typed helper maps
# each String of its input through, and that gives a literal Float, the
# String's to_f, or nil, takes a String and gives a Float or nil.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads the application's model files and the report
# of the object contract, and writes signatures. It runs no code of the
# application; numeric_parsers_conformance.rb runs a parser of its own.

require "prism"
require_relative "../../contract"
require_relative "../../../values/portable_numeric"

module Contracts
  class NumericParsers < Contract
    about "A private method that a helper maps each String of its input through, and that gives a literal Float, to_f, or nil, takes a String and gives a Float or nil."
    # Where the chain typed these parsers: after the tallies of the object
    # classes, before the notes on the parsed collections.
    after "tally"

    # It reads Ruby's own String and Float methods, and no gem.
    observed_by "numeric_parsers_conformance"
    assumes "ordinary String comparison, match? and to_f",
      "the constructor input hypothesis applies to the private helper"

    SIGNATURE = "(::String) -> ::Float?"

    def self.write(page)
      # The object contract notes its rows, an empty list where it typed no class.
      objects = page.report.dig(:contracts, :objects, :rows) || []
      rows = []
      objects.each do |object|
        next unless object[:input] == "::Array[::String]"
        klass = PortableSchema.parse(page.files.fetch(object[:path])).grep(Prism::ClassNode).find { _1.constant_path.slice == object[:owner] }
        definitions = klass.body.body.grep(Prism::DefNode).to_h { [_1.name, _1] }
        sites = PortableNumeric.map_sites(definitions.fetch(object[:helper].to_sym))
        after_private = false
        klass.body.body.each do |node|
          after_private ||= node.is_a?(Prism::CallNode) && node.slice == "private"
          next unless after_private && node.is_a?(Prism::DefNode)
          uses = sites.select { _1[:parser] == node.name }
          next if uses.empty? || !node.name.match?(/\A[a-z_]\w*[!?]?\z/)
          exits = parser(node) or next
          rows << { owner: object[:owner], path: object[:path], method: node.name, line: node.location.start_line,
                    uses:, exits:, input: "::String", type: "::Float?" }
          page.add("class ::#{object[:owner]}\n  private\n  def #{node.name}: #{SIGNATURE}\nend\n")
        end
      end
      # The numeric and formatting contracts read the parsers, an empty
      # list too.
      page.note(parsers: rows)
    end

    def self.literal_argument(call, input, name, shape)
      return false unless PortableTally.call?(call, input, name) && !call.block && call.arguments&.arguments&.one?
      call.arguments.arguments.first.is_a?(shape)
    end

    # Each exit of a parser, with what it gives, or nil for a method of
    # another shape: guards `return <Float> if input == "<text>"`, then
    # `input.match?(/.../) ? input.to_f : nil`.
    def self.parser(method)
      input = PortableObjects.parameter(method)
      return unless input && method.body.is_a?(Prism::StatementsNode)
      *guards, tail = method.body.body
      exits = guards.map do |guard|
        return unless PortableTally.returns?(guard) &&
                      literal_argument(guard.predicate, input, :==, Prism::StringNode)
        arg = guard.statements.body.first.arguments&.arguments
        return unless arg&.one? && arg.first.is_a?(Prism::FloatNode)
        { line: guard.location.start_line, result: "::Float" }
      end
      return unless tail.is_a?(Prism::IfNode) &&
                    literal_argument(tail.predicate, input, :match?, Prism::RegularExpressionNode)
      yes = tail.statements
      no = tail.subsequent
      return unless yes&.body&.one? && no.is_a?(Prism::ElseNode) && no.statements&.body&.one?
      converted = yes.body.first
      return unless PortableTally.call?(converted, input, :to_f) && !converted.arguments && !converted.block &&
                    no.statements.body.first.is_a?(Prism::NilNode)
      exits + [{ line: converted.location.start_line, result: "::Float" },
               { line: no.statements.body.first.location.start_line, result: "nil" }]
    end

    # A parser gives a Float or nil, and a Float alone is refused. A
    # parser is private, so the probe calls it from a subclass of its
    # owner; a probe inherits from one class, so it shows the parsers of
    # the first owner.
    def self.examples(probe, report)
      rows = report.fetch("parsers")
      owner = rows.first&.fetch("owner") or return
      probe.inherits owner
      rows.select { _1.fetch("owner") == owner }.each do |row|
        probe.accepts "#{row.fetch('method')}(s)", s: "::String", as: "::Float?"
        probe.refuses "#{row.fetch('method')}(s)", s: "::String", as: "::Float"
      end
    end

    # For each parser: the written RBS takes a String and gives a Float or
    # nil, its exits give a Float and nil, and Lean proves that a token
    # gives no value exactly when it is invalid.
    def self.certify(lean, report, signatures)
      report.fetch("parsers").each do |row|
        written = signatures.overloads("::#{row.fetch('owner')}", row.fetch("method"))
        raise "#{row.fetch('owner')}##{row.fetch('method')} is written as #{written.inspect}, not #{SIGNATURE}" unless written == ["(#{row.fetch('input')}) -> #{row.fetch('type')}"]
        returns = row.fetch("exits").map { _1.fetch("result") }.uniq.sort
        raise "#{row.fetch('owner')}##{row.fetch('method')} gives #{returns.inspect}" unless returns == ["::Float", "nil"]
        lean.state "∀ t : Token, parse t = none ↔ t = .invalid", by: "invalid_is_absent",
          about: "#{row.fetch('owner')}##{row.fetch('method')}"
      end
    end
  end
end

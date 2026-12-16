# frozen_string_literal: true

# Builds parsers of a made-up grammar with the locked Parslet, and hands
# the contract whether each rule's block ran with self the parser whose
# method it is, got that parser as its argument, and ran once.
#
# It runs on the archives: the form installs the locked parslet for a
# child Ruby, which needs nothing else.

require_relative "../../../conformance"

Contracts::Conformance.run("rule_blocks", on: :archives) do |check|
  require "parslet"

  seen = []
  grammar = Class.new(Parslet::Parser) do
    rule(:letter) { |argument| seen << [self, argument]; match("[a-z]") }
    rule(:word) { letter.repeat(1) }
    root(:word)
  end
  subclass = Class.new(grammar)
  parsers = { "parser" => grammar.new, "another" => grammar.new, "subclass" => subclass.new }
  ran = check.observing do
    parsers.to_h do |label, parser|
      seen.clear
      2.times { parser.parse("abc") }
      [label, seen.dup]
    end
  end
  check.holds("the rule's method is the one rule defines in the locked Parslet") do
    file = File.join(Gem.loaded_specs.fetch("parslet").full_gem_path, "lib/parslet.rb")
    parsers.values.all? { _1.method(:letter).source_location&.first == file }
  end
  check.holds("a rule names the same entity each time on one parser") { parsers.values.all? { _1.letter.equal?(_1.letter) } }
  check.saw(
    self: ran.to_h { |label, calls| [label, calls.map(&:first).all? { _1.equal?(parsers.fetch(label)) } && !calls.empty?] },
    argument: ran.to_h { |label, calls| [label, calls.map(&:last).all? { _1.equal?(parsers.fetch(label)) } && !calls.empty?] },
    once: ran.to_h { |label, calls| [label, calls.size == 1] }
  )
end

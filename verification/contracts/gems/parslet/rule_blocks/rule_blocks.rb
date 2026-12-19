# frozen_string_literal: true

# The contract of a Parslet rule's block: `rule(:name) { ... }` in a
# parser class defines the method `name`, and the block runs with self
# the parser that calls it, which instance_eval also passes as the
# block's one argument. So a call in the block, such as `str("a")` or
# another rule, is a call on the parser. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads what the conformance saw and writes
# signatures. It loads no gem of the application;
# rule_blocks_conformance.rb does, in a child Ruby.

require_relative "../../../contract"

module Contracts
  class RuleBlocks < Contract
    about "The block of a Parslet rule runs with self the parser whose method the rule defines, which is also the block's one argument."

    RULE = "Parslet::ClassMethods#rule"
    # The markers are written out: premises are read from the text, with no
    # interpolation.
    stands_on "parslet",
      "lib/parslet.rb" => [
        "Parslet::ClassMethods#rule: self.instance_eval(&definition)",
        "Parslet::ClassMethods#rule: @rules[name] = Atoms::Entity.new(name, opts[:label], &definition_closure)"
      ],
      "lib/parslet/atoms/entity.rb" => [
        "Parslet::Atoms::Entity#initialize: @block = block",
        "Parslet::Atoms::Entity#parslet: @parslet = @block.call"
      ]
    at_run_time "the parser that calls the rule's method", free: "rule defines an instance method, so self in its body is whichever parser the app calls it on, and the type says instance"
    at_run_time "the rule's name and label", free: "the type leaves both untyped"
    # It builds parsers of a made-up grammar and reads self in each block.
    observed_by "rule_blocks_conformance", on: :archives
    assumes "no file of the application defines rule again on a parser class, or calls the block that rule keeps in another way"

    # The block is optional: rule with no block defines a method that
    # fails only when it runs, and the type refuses no call Ruby takes.
    # instance_eval passes the parser as the block's argument.
    TYPE = "(untyped name, ?untyped opts) ?{ (instance) [self: instance] -> untyped } -> untyped"
    gives RULE, TYPE, by: [RULE, "Parslet::Atoms::Entity#initialize", "Parslet::Atoms::Entity#parslet"]

    # What the conformance must see: for a parser, another parser of the
    # same class, and a parser of a subclass, whether the block ran with
    # self that parser and got it as its argument, and whether it ran once.
    SAME = { "parser" => true, "another" => true, "subclass" => true }.freeze
    SEEN = { "self" => SAME, "argument" => SAME, "once" => SAME }.freeze

    # The parsers as Lean names them.
    LABELS = { "parser" => ".parser", "another" => ".another", "subclass" => ".subclass" }.freeze

    # Lean decides what the conformance saw for each parser against the
    # model of instance_eval and the kept entity.
    def self.certify(lean, report, _signatures)
      seen = report.fetch("observations")
      rows = seen.fetch("self").keys.map do |label|
        lean.tuple(LABELS.fetch(label, ".other"), *%w[self argument once].map { seen.fetch(_1).fetch(label, false).to_s })
      end
      lean.decide "agrees", lean.list(rows), about: "Each parser's block ran with self the parser, got it as its argument, and ran once over two parses."
    end

    def self.write(page)
      page.observed(**SEEN)
      return unless page.text.match?(/^module ::Parslet::ClassMethods\b/)

      page.add("module ::Parslet::ClassMethods\n  def rule: #{TYPE}\nend\n")
    end
  end
end

# frozen_string_literal: true

# The contract of blank? and present? of nil, false, and true: each body
# in Active Support is one literal, so nil.present? gives false and
# nil.blank? gives true. A checker drops nil from a value after a guard
# with either only when the type says so. README.md beside this file says
# what it stands on.
#
# Boundary: this file reads what the conformance saw and writes
# signatures. It loads no gem of the application;
# blank_literals_conformance.rb does.

require_relative "../../../contract"

module Contracts
  class BlankLiterals < Contract
    about "blank? and present? of nil, false, and true give the literal that each body is: nil and false are blank, true is present."
    # core_ext gives Object's blank? and present? bool first; these are
    # narrower declarations of the same names on three of its subclasses.
    after "core_ext"

    # The literal that blank? and present? give, for each owner.
    LITERALS = { "NilClass" => [true, false], "FalseClass" => [true, false], "TrueClass" => [false, true] }.freeze

    stands_on "activesupport",
      "lib/active_support/core_ext/object/blank.rb" => LITERALS.flat_map { |owner, (blank, present)|
        ["#{owner}#blank?: #{blank}", "#{owner}#present?: #{present}"]
      }
    at_run_time "the receiver", free: "each body is one literal and reads nothing, not even self"
    # It calls each method on nil, false, and true, and reads where Ruby
    # finds each one.
    observed_by "blank_literals_conformance"
    assumes "no file of the application defines blank? or present? again on NilClass, FalseClass, or TrueClass"

    # The types the gem ships, which the pipeline writes too. A literal and
    # not bool: Steep and scarp drop nil after `x.present?` only when nil's
    # present? gives false.
    LITERALS.each do |owner, (blank, present)|
      gives "#{owner}#blank?", "() -> #{blank}", by: ["#{owner}#blank?"]
      gives "#{owner}#present?", "() -> #{present}", by: ["#{owner}#present?"]
    end

    # What the conformance must see: what each call gave, and the file
    # Ruby names for each method.
    GAVE = LITERALS.to_h { |owner, (blank, present)| [owner, [blank, present]] }
    FILE = "lib/active_support/core_ext/object/blank.rb"
    SEEN = { "gave" => GAVE, "files" => LITERALS.keys.to_h { [_1, [FILE, FILE]] } }.freeze

    def self.write(page)
      page.observed(**SEEN)
      LITERALS.each do |owner, (blank, present)|
        page.add("class ::#{owner}\n  def blank?: () -> #{blank}\n  def present?: () -> #{present}\nend\n")
      end
    end

    # The owners as Lean names them.
    OWNERS = { "NilClass" => ".nil", "FalseClass" => ".false", "TrueClass" => ".true" }.freeze

    # Lean decides what each call gave and the returns the signatures of
    # the run write, against the six literal bodies.
    def self.certify(lean, report, signatures)
      rows = report.fetch("observations").fetch("gave").map do |owner, (blank, present)|
        written = %w[blank? present?].map { lean.string(signatures.returns(owner, _1).to_s) }
        lean.tuple(OWNERS.fetch(owner), lean.tuple(blank.to_s, present.to_s), lean.tuple(*written))
      end
      lean.decide "agrees", lean.list(rows), about: "nil and false gave blank, true gave present, and the written returns are those literals."
    end

    # The uses name only nil, false, and true, so they hold whether or not
    # a stage before declared present? on any other class.
    def self.examples(probe, _report)
      probe.accepts "nil.present?", as: "false"
      probe.accepts "value.present? ? value : true", value: "true?", as: "true"
      probe.accepts "value.blank? ? true : value", value: "true?", as: "true"
      probe.accepts "flag.blank?", flag: "bool", as: "bool"
      probe.refuses "value", value: "true?", as: "true"
      probe.refuses "nil.blank?", as: "false"
      probe.refuses "nil.present?(1)", as: "false", because: "Ruby::UnexpectedPositionalArgument"
    end
  end
end

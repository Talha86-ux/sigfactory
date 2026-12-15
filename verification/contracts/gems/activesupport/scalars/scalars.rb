# frozen_string_literal: true

# The contract of scalar returns: String#blank? as Active Support defines
# it, String#[] at offset zero with a literal length that the
# application's code uses, and Integer#clamp with integer or nil bounds.
# README.md beside this file says what it stands on.
#
# Boundary: this file reads the application's checked files and the
# signatures written so far, and writes signatures. It loads no gem of the
# application; scalars_conformance.rb does.

require "prism"
require_relative "../../../contract"

module Contracts
  class Scalars < Contract
    about "String#blank? gives a bool, String#[] at offset zero with a literal length the application uses gives a String, and Integer#clamp with integer or nil bounds gives an Integer."
    # Where the chain refined these returns: after the effects, before the
    # constants.
    after "effects"

    # Only blank? stands on these lines: a lock without them still gets the
    # slices and clamp, as the stage before the move wrote them.
    stands_on "activesupport", { "lib/active_support/core_ext/object/blank.rb" => [
      "String#blank?: empty? ||", "String#blank?: BLANK_RE.match?(self)", "String#blank?: ENCODED_BLANKS[self.encoding].match?(self)"
    ] }, part: :blank do |source|
      # A body of another shape may give other than a bool, so the
      # contract reads the shape and writes nothing for it then.
      line = blank_line(Prism.parse(source).value)
      { blank_line: line } if line
    end
    derives "that String#blank? is `empty? || <a match? on a pattern>`, read from the locked method"
    at_run_time "String::BLANK_RE", free: "the pattern changes which strings are blank, not that match? gives true or false"
    at_run_time "String::ENCODED_BLANKS", free: "a pattern of the map changes which strings are blank, not that match? gives true or false"
    # It runs blank?, the slices, and clamp on the bundle's own gems and Ruby.
    observed_by "scalars_conformance"
    assumes "ordinary CRuby String#[] and Integer#clamp", "standard Active Support String extension loaded"

    # The largest length that the written literal type takes.
    LENGTHS = (0..2_147_483_647)

    # The written signatures stand only on what the conformance ran: it
    # stops the contract when it did not run, or ran on other files.
    def self.write(page)
      page.observed
      sites = prefixes(page.files)
      lengths = sites.map { _1[:length] }.uniq.sort
      declarations = []
      declarations << "  def blank?: () -> bool" if page.part?(:blank)
      unless lengths.empty?
        arms = lengths.map { "(0, #{_1}) -> ::String" }
        declarations << "  def []: #{(arms + ['...']).join("\n    | ")}"
      end
      page.add("class ::String\n#{declarations.join("\n")}\nend\n") unless declarations.empty?
      page.add(<<~RBS)
        class ::Integer
          def clamp: (::Integer?, ::Integer?) -> ::Integer
                   | ...
        end
      RBS
      page.note(prefixes: sites)
    end

    # The line of `String#blank?` when its body is one `empty? || ...` whose
    # right side calls match? on each pattern, else nil.
    def self.blank_line(tree)
      string = tree.statements.body.grep(Prism::ClassNode).find { _1.constant_path.slice == "String" }
      method = string&.body&.body&.grep(Prism::DefNode)&.find { _1.name == :blank? }
      return unless method && !method.receiver && !method.parameters && method.body.is_a?(Prism::StatementsNode)
      body = method.body.body
      return unless body.one? && body.first.is_a?(Prism::OrNode) && body.first.left.slice == "empty?"
      calls = %w[BLANK_RE.match?(self) ENCODED_BLANKS[self.encoding].match?(self)]
      return unless calls.all? { |call| body.first.right.breadth_first_search { _1.is_a?(Prism::CallNode) && _1.slice == call } }
      method.location.start_line
    end

    # Each call `x[0, N]` with a literal length N and no block, with its place.
    def self.prefixes(files)
      files.flat_map do |path, source|
        sites = []
        Prism.parse(source).value.breadth_first_search do |node|
          if node.is_a?(Prism::CallNode) && node.name == :[] && node.receiver && !node.block
            start, length, extra = node.arguments&.arguments
            if !extra && start.is_a?(Prism::IntegerNode) && start.value.zero? &&
               length.is_a?(Prism::IntegerNode) && LENGTHS.cover?(length.value)
              sites << { path:, line: node.location.start_line, length: length.value }
            end
          end
          false
        end
        sites
      end
    end

    # A clamp with a nil bound gives an Integer and one with a Float bound
    # does not; a prefix gives a String and a slice past the start may not;
    # blank? gives a bool and no String, where it was written.
    def self.examples(probe, report)
      probe.accepts "5.clamp(0, s)", s: "::Integer?", as: "::Integer"
      probe.refuses "5.clamp(0, s)", s: "::Float", as: "::Integer"
      report.fetch("prefixes").map { _1.fetch("length") }.uniq.sort.each do |length|
        probe.accepts "s[0, #{length}]", s: "::String", as: "::String"
        probe.refuses "s[1, #{length}]", s: "::String", as: "::String"
      end
      # A lock where the lines of blank? do not stand gets no blank?.
      return unless report.fetch("parts").include?("blank")

      probe.accepts "s.blank?", s: "::String", as: "bool"
      probe.refuses "s.blank?", s: "::String", as: "::String"
    end

    # A written overload of String#[], as RBS prints it.
    OVERLOAD = /\A\((-?\d+), (-?\d+)\) -> (.+)\z/

    def self.certify(lean, report, signatures)
      seen = report.fetch("prefixes").map { _1.fetch("length") }.uniq.sort
      # The lengths are what the read of the files found; the overloads are
      # what the written RBS declares. Lean compares them.
      written = signatures.overloads("::String", :[]).map do |overload|
        offset, length, returned = OVERLOAD.match(overload)&.captures || raise("String#[] is written as #{overload}, which is no slice of the model")
        lean.record(offset: "(#{Integer(offset)} : Int)", length: "(#{Integer(length)} : Int)", returnsString: returned == "::String")
      end
      lean.decide "checkPrefixes", lean.list(seen.map { "(#{_1} : Int)" }), lean.list(written), about: "the prefixes of String#[]"
    end
  end
end

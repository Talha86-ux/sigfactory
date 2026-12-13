# frozen_string_literal: true

# Reparse the asserted result arms and relate the finite live probes to
# an independent model. No Ruby source or arbitrary strings enter Lean.
require "rbs"
require "json"

module TestCertificates
  def self.boolean(b)
    raise "Expected boolean" unless b == true || b == false
    b.to_s
  end

  def self.proof(row, index)
    inputs = row.fetch("inputs")
    constructor, first, last = case row.fetch("args").first
    when "assert_equal" then ["equal", "nil_expected", "equal"]
    when "assert_empty" then ["empty", "responds", "empty"]
    else raise "Unexpected assertion"
    end
    count = row.fetch("assertions")
    raise unless count.is_a?(Integer) && count.positive? && index.is_a?(Integer) && index >= 0
    result = boolean(row.fetch("success")) == "true" ? "some true" : "none"
    args = [first, last].map { boolean(inputs.fetch(_1)) }.join(" ")
    "theorem probe_#{index} : run (.#{constructor} #{args}) = ⟨#{result}, #{count}⟩ := by decide"
  end

  def self.render(text, trace)
    decl = RBS::Parser.parse_signature(text).last.find { _1.name.to_s == "::Minitest::Assertions" }
    raise unless decl.members.map(&:name).sort == %i[assert_empty assert_equal]
    results = decl.members.map do |member|
      raise unless member.overloads.one?
      type = member.overloads.first.method_type.type.return_type
      raise unless type.is_a?(RBS::Types::Literal)
      boolean(type.literal)
    end
    raise unless results.uniq.one?
    rows = trace.fetch("trials")
    raise unless rows.size == 7
    lines = ["import Assertions", "open Sigfactory.Assertions",
             "theorem assertionResult (c : Check) (b : Bool) (h : (run c).result = some b) : b = #{results.first} := normal c b h"]
    rows.each_with_index { |row, index| lines << proof(row, index) }
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  trace = JSON.parse(File.read("#{root}/test_trace.json"))
  File.write("#{root}/ShopAssertions.lean", TestCertificates.render(File.read("#{root}/testing.rbs"), trace))
end

# frozen_string_literal: true

# Check that each declared request helper of ActionController::TestCase
# takes exactly the keywords ControllerTest.helperKeywords gives for the
# locked process.
require "json"
require "rbs"

module ControllerTestCertificates
  def self.render(text, report)
    lines = ["import ControllerTest", "open Sigfactory.ControllerTest"]
    return lines unless report["sources"]
    process = report.fetch("process")
    members = RBS::Parser.parse_signature(text).last.grep(RBS::AST::Declarations::Class).
      select { _1.name.to_s == "::ActionController::TestCase" }.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition)
    %w[get post patch put delete head].each do |verb|
      member = members.find { _1.name.to_s == verb } or raise "Missing #{verb}"
      raise "Unexpected #{verb} overloads" unless member.overloads.one?
      keywords = member.overloads.first.method_type.type.optional_keywords.keys.map(&:to_s)
      list = ->(names) { "[" + names.map { "\"#{_1}\"" }.join(", ") + "]" }
      lines << "theorem controller_#{verb}_keywords : helperKeywords #{list.(process)} = #{list.(keywords)} := by decide"
    end
    lines
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("controller_tests")
  lines = ControllerTestCertificates.render(File.read(File.join(output, "integrated.rbs")), report)
  File.write(File.join(output, "ControllerTestChecks.lean"), lines.join("\n") + "\n")
end

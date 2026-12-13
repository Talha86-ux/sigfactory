# frozen_string_literal: true

require "json"
require "rbs"

output = ARGV.fetch(0)
facts = JSON.parse(File.read("#{output}/portable.json")).fetch("scalars")
decls = RBS::Parser.parse_signature(File.read("#{output}/scalars.rbs")).last
string_class = decls.reverse.find { _1.name.to_s == "::String" }
prefix = string_class&.members&.find { _1.name == :[] }
expected = facts.fetch("prefixes").map { _1.fetch("length") }.uniq.sort
actual = prefix ? prefix.overloads.map do |arm|
  fn = arm.method_type.type
  offset, length = fn.required_positionals.map(&:type)
  raise unless offset.is_a?(RBS::Types::Literal) && offset.literal == 0 &&
               length.is_a?(RBS::Types::Literal) && length.literal.is_a?(Integer) &&
               length.literal >= 0 && fn.return_type.to_s == "::String"
  length.literal
end : []
raise unless actual == expected
lean = ["import Scalar", "open Sigfactory.Scalar"]
actual.each_with_index do |length, i|
  lean << "theorem prefix_#{i} (size : Nat) : slice size 0 #{length} = some (min size #{length}) := zero_offset size #{length}"
end
File.write("#{output}/ScalarChecks.lean", lean.join("\n") + "\n")

# frozen_string_literal: true

require "json"
require "rbs"

output = ARGV.fetch(0)
rows = JSON.parse(File.read("#{output}/portable.json")).fetch("objects")
declarations = RBS::Parser.parse_signature(File.read("#{output}/objects.rbs")).last
kinds = { "::String" => ".string", "::Integer" => ".integer", "bool" => ".bool", "nil" => ".nil",
          "::Float" => ".float", "::Regexp" => ".regexp", "::Symbol" => ".symbol" }
lean = ["import ObjectTuple", "open Sigfactory.ObjectTuple"]
rows.each do |row|
  declaration = declarations.find { _1.name.to_s == "::#{row.fetch('owner')}" }
  by_name = declaration.members.grep(RBS::AST::Members::MethodDefinition).to_h { [_1.name.to_s, _1] }
  returned = by_name.fetch(row.fetch("helper")).overloads.fetch(0).method_type.type.return_type
  raise unless returned.is_a?(RBS::Types::Tuple)
  slots = row.fetch("slots")
  expected = slots.values
  raise unless returned.types.map(&:to_s) == expected
  reference = "[#{expected.map { kinds.fetch(_1) }.join(', ')}]"
  row.fetch("readers").each do |method, slot|
    type = by_name.fetch(method).overloads.fetch(0).method_type.type.return_type.to_s
    index = slots.keys.index(slot)
    row.fetch("exits").each do |exit|
      tags = "[#{exit.fetch('types').map { kinds.fetch(_1) }.join(', ')}]"
      lean << "theorem reader_#{lean.size} : (stored #{slots.size} (#{tags} : List Tag))[#{index}]? = some #{kinds.fetch(type)} := by"
      lean << "  simpa using (checked_read (#{reference} : List Tag) #{tags} #{index} (by decide) (by decide))"
    end
  end
end
File.write("#{output}/ObjectChecks.lean", lean.join("\n") + "\n")

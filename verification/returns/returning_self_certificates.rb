# frozen_string_literal: true

require "json"
require "rbs"

output = ARGV.fetch(0)
runtime = JSON.parse(File.read("#{output}/runtime.json"))
observations = runtime.fetch("receiver_returns").to_h { [_1.fetch("key"), _1] }
emitted = JSON.parse(File.read("#{output}/sig/evidence.json")).fetch("emitted")
decls = RBS::Parser.parse_signature(File.read("#{output}/sig/readers.rbs")).last
methods = decls.flat_map do |decl|
  decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
    [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
  end
end.to_h
lean = ["import ReturningSelf", "open Sigfactory.ReturningSelf"]
emitted.select { _1.fetch("evidence")["receiver"] }.each do |entry|
  key = entry.fetch("key")
  observed = observations.fetch(key)
  raise "Missing receiver conformance" unless observed.fetch("cases").positive?
  method = methods.fetch(key.last(3))
  raise "Multiple overloads" unless method.overloads.one?
  type = method.overloads.first.method_type
  fn = type.type
  closed = type.type_params.empty? && type.block.nil? &&
           fn.optional_positionals.empty? && fn.trailing_positionals.empty? &&
           fn.required_keywords.empty? && fn.optional_keywords.empty? && !fn.rest_positionals && !fn.rest_keywords
  raise "Lost receiver contract" unless closed && fn.return_type.is_a?(RBS::Types::Bases::Self) &&
    fn.required_positionals.map { _1.type.to_s } == Array.new(observed.fetch("arity"), "top")
  lean << "theorem receiver_#{lean.size} {R : Type} : Preserves (Body.identity : Body R) := identity"
end
File.write("#{output}/SelfChecks.lean", lean.join("\n") + "\n")

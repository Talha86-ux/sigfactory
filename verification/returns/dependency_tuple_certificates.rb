# frozen_string_literal: true

# Compare a tuple in a dependency signature with its observed items.
# Only a literal or a named argument can explain an item.

require_relative "../contracts/contract"
require "json"
require "rbs"
require_relative "branch_certificates"

module DependencyTupleCertificates
  def self.parameters(type)
    fn = type.type
    raise "Open tuple function" unless !type.block && !fn.rest_keywords && !fn.rest_positionals &&
      fn.required_keywords.empty? && fn.optional_keywords.empty? &&
      fn.optional_positionals.empty? && fn.trailing_positionals.empty?
    ordinals = {}
    vars = type.type_params.map(&:name)
    fn.required_positionals.each_with_index do |parameter, position|
      leaf = parameter.type
      next if leaf.is_a?(RBS::Types::Bases::Top)
      raise "Tuple argument must carry its unique slot" unless leaf.is_a?(RBS::Types::Variable) &&
        vars.include?(leaf.name) && !ordinals.key?(leaf.name)
      ordinals[leaf.name] = position
    end
    raise "Missing tuple type variable" unless ordinals.keys.sort == vars.sort
    [fn.required_positionals.size, ordinals, fn.return_type]
  end

  def self.item(leaf, ordinals)
    leaf.is_a?(RBS::Types::Variable) ? { "slot" => ordinals.fetch(leaf.name) } : { "type" => leaf.to_s }
  end

  def self.extract(type)
    arity, ordinals, result = parameters(type)
    raise "Expected tuple result" unless result.is_a?(RBS::Types::Tuple)

    items = result.types.map do |leaf|
      item(leaf, ordinals)
    end
    [arity, items]
  end

  def self.shape(arity, items)
    list = items.map do |item|
      if item.key?("slot")
        ".slot #{Integer(item.fetch('slot'))}"
      else
        ".constant #{BranchCertificates::KINDS.fetch(item.fetch('type'))}"
      end
    end
    "⟨#{Integer(arity)}, [#{list.join(', ')}]⟩"
  end

  def self.render(emitted, observations, text)
    methods = RBS::Parser.parse_signature(text).last.flat_map do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
        [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
      end
    end.to_h
    witnesses = observations.to_h { [_1.fetch("key"), _1] }
    lean = ["import DependencyTuple", "open Sigfactory.DependencyTuple"]
    emitted.each do |row|
      next unless row.fetch("evidence")["tuple"]
      key = row.fetch("key")
      observed = witnesses.fetch(key)
      raise "Missing tuple conformance" unless observed.fetch("cases").positive?
      member = methods.fetch(key.last(3))
      raise "Ambiguous tuple function" unless member.overloads.one?
      arity, items = extract(member.overloads.first.method_type)
      source = shape(observed.fetch("arity"), observed.fetch("items"))
      declaration = shape(arity, items)
      lean << "theorem tuple_#{lean.size} : check #{source} #{declaration} = true := #{Contracts::Lean::DECIDED}"
    end
    lean.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  sig = File.join(output, "sig")
  entries = JSON.parse(File.read(File.join(sig, "evidence.json"))).fetch("emitted")
  observations = JSON.parse(File.read(File.join(output, "runtime.json"))).fetch("tuples")
  text = File.read(File.join(sig, "readers.rbs"))
  proof = DependencyTupleCertificates.render(entries, observations, text)
  File.write(File.join(output, "DependencyTuples.lean"), proof)
end

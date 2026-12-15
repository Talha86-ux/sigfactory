# frozen_string_literal: true

# Compare a record in a dependency signature with its observed fields.
# The tuple checker supplies the rules for arguments and values.

require_relative "../contracts/contract"
require_relative "dependency_tuple_certificates"

module DependencyRecordCertificates
  def self.extract(type)
    arity, ordinals, result = DependencyTupleCertificates.parameters(type)
    raise "Expected a record with required keys" unless result.is_a?(RBS::Types::Record) && result.optional_fields.empty?
    fields = result.fields.to_h do |key, leaf|
      raise "Non-symbol record key" unless key.is_a?(Symbol)
      [key.to_s, DependencyTupleCertificates.item(leaf, ordinals)]
    end
    [arity, fields]
  end

  def self.shape(arity, fields)
    items = fields.sort.map do |name, item|
      raise "Unsupported record key" unless name.match?(/\A[a-zA-Z_]\w*\z/)
      descriptor = if item.key?("slot")
                     ".slot #{Integer(item.fetch('slot'))}"
                   else
                     ".constant #{BranchCertificates::KINDS.fetch(item.fetch('type'))}"
                   end
      "(#{name.dump}, #{descriptor})"
    end
    "⟨#{Integer(arity)}, [#{items.join(', ')}]⟩"
  end

  def self.render(emitted, observations, text)
    methods = RBS::Parser.parse_signature(text).last.flat_map do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
        [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
      end
    end.to_h
    witnesses = observations.to_h { [_1.fetch("key"), _1] }
    lean = ["import DependencyRecord", "open Sigfactory.DependencyRecord"]
    emitted.each do |row|
      next unless row.fetch("evidence")["record"]
      key = row.fetch("key")
      observed = witnesses.fetch(key)
      raise "Missing record conformance" unless observed.fetch("cases").positive?
      member = methods.fetch(key.last(3))
      raise "Ambiguous record function" unless member.overloads.one?
      arity, fields = extract(member.overloads.first.method_type)
      source = shape(observed.fetch("arity"), observed.fetch("fields"))
      declaration = shape(arity, fields)
      lean << "theorem record_#{lean.size} : check #{source} #{declaration} = true := #{Contracts::Lean::DECIDED}"
    end
    lean.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  sig = File.join(output, "sig")
  entries = JSON.parse(File.read(File.join(sig, "evidence.json"))).fetch("emitted")
  observations = JSON.parse(File.read(File.join(output, "runtime.json"))).fetch("records")
  text = File.read(File.join(sig, "readers.rbs"))
  proof = DependencyRecordCertificates.render(entries, observations, text)
  File.write(File.join(output, "DependencyRecords.lean"), proof)
end

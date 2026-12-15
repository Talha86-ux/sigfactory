# frozen_string_literal: true

# Check a return through local variables against its signature.
# Only the writes and the final expression in the evidence are checked.

require_relative "../contracts/contract"
require_relative "branch_certificates"
require_relative "projection_certificates"

module LocalReturnCertificates
  def self.string(value)
    raise "Unsupported local name" unless value.match?(/\A[a-zA-Z_]\w*\z/)
    value.dump
  end

  def self.expression(term)
    return ".local #{string(term.fetch('local'))}" if term.key?("local")
    ".literal #{BranchCertificates::KINDS.fetch(term.fetch('type'))}"
  end

  def self.render(emitted, observations, text)
    declarations = RBS::Parser.parse_signature(text).last
    methods = declarations.flat_map do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
        [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
      end
    end.to_h
    witnesses = observations.to_h { [_1.fetch("key"), _1] }
    lines = ["import LocalReturn", "open Sigfactory.LocalReturn"]
    emitted.each do |entry|
      next unless entry.fetch("evidence")["flow"]
      key = entry.fetch("key")
      conformance = witnesses.fetch(key)
      flow = conformance.fetch("flow")
      member = methods.fetch(key.last(3))
      raise "Invalid local return conformance or signature" unless conformance.fetch("cases").positive? && member.overloads.one?
      method = member.overloads.first.method_type
      formals = conformance.fetch("formals")
      output = expression(flow.fetch("output"))
      writes = flow.fetch("writes").map { |write| "(#{string(write.fetch('target'))}, #{expression(write.fetch('source'))})" }
      declared = if entry.fetch("evidence").key?("projection")
                   arity, slot = ProjectionCertificates.selection(method)
                   raise "Changed arguments" unless arity == formals.size
                   ".slot #{slot}"
                 else
                   fn = method.type
                   raise "Changed arguments" unless fn.required_positionals.map { _1.type.to_s } == Array.new(formals.size, "top")
                   ".constant #{BranchCertificates::KINDS.fetch(fn.return_type.to_s)}"
                 end
      lines << "theorem binding_#{lines.size} :"
      lines << "    check [#{formals.map { string(_1) }.join(', ')}] [#{writes.join(', ')}] (#{output}) (#{declared}) = true := #{Contracts::Lean::DECIDED}"
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  signature = File.join(output, "sig")
  entries = JSON.parse(File.read(File.join(signature, "evidence.json"))).fetch("emitted")
  observations = JSON.parse(File.read(File.join(output, "runtime.json"))).values_at("projections", "literals").flatten
  text = File.read(File.join(signature, "readers.rbs"))
  proof = LocalReturnCertificates.render(entries, observations, text)
  File.write(File.join(output, "LocalReturns.lean"), proof)
end

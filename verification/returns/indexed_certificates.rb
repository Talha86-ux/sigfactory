# frozen_string_literal: true

# Check an array lookup against the declared array argument and result.
# The evidence supplies the writes and the chosen indices.

require_relative "../contracts/contract"
require_relative "local_return_certificates"

module IndexedCertificates
  def self.extract(type)
    fn = type.type
    variables = type.type_params
    raise "Open array signature" unless variables.one? && variables.first.upper_bound.nil? && !type.block &&
      fn.optional_positionals.empty? && fn.trailing_positionals.empty? && !fn.rest_positionals &&
      fn.required_keywords.empty? && fn.optional_keywords.empty? && !fn.rest_keywords
    variable = variables.first.name.to_s
    params = fn.required_positionals.map { _1.type.to_s }
    raise "Wrong array parameter" unless params.count("::Array[#{variable}]") == 1 &&
      (params - ["top", "::Array[#{variable}]"]).empty?
    result = fn.return_type
    if result.is_a?(RBS::Types::Tuple)
      raise "Nonoptional tuple slot" unless result.types.any? && result.types.all? { _1.to_s == "#{variable}?" }
      [params.size, params.index("::Array[#{variable}]"), result.types.size]
    else
      raise "Wrong nullable array contract" unless result.to_s == "#{variable}?"
      [params.size, params.index("::Array[#{variable}]")]
    end
  end

  def self.atom(row)
    if row.key?("index")
      return ".atIndex #{LocalReturnCertificates.string(row.fetch('local'))} (#{Integer(row.fetch('index'))})"
    end
    LocalReturnCertificates.expression(row)
  end

  def self.term(row)
    return ".atom (#{atom(row)})" unless row.key?("tuple")
    ".tuple [#{row.fetch('tuple').map { atom(_1) }.join(', ')}]"
  end

  def self.render(entries, conformance, text)
    methods = RBS::Parser.parse_signature(text).last.flat_map do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).map do |method|
        [[decl.name.to_s.delete_prefix("::"), method.kind == :singleton, method.name.to_s], method]
      end
    end.to_h
    witnesses = conformance.to_h { [_1.fetch("key"), _1] }
    lines = ["import IndexedReturn", "open Sigfactory.IndexedReturn"]
    entries.each do |entry|
      next unless entry.fetch("evidence")["indexed"]
      key = entry.fetch("key")
      observed = witnesses.fetch(key)
      member = methods.fetch(key.last(3))
      raise "Missing array conformance" unless observed.fetch("cases").positive? && member.overloads.one?
      arity, slot, width = extract(member.overloads.first.method_type)
      formals = observed.fetch("formals")
      raise "Different arity" unless arity == formals.size
      source = observed.fetch("indexed")
      writes = source.fetch("writes").map do |row|
        "(#{LocalReturnCertificates.string(row.fetch('target'))}, #{term(row.fetch('source'))})"
      end
      names = formals.map { LocalReturnCertificates.string(_1) }.join(", ")
      if width
        indices = source.fetch("indices").map { Integer(_1) }.join(", ")
        lines << "theorem lookup_#{lines.size} : verifiesTuple [#{names}] [#{writes.join(', ')}]"
        lines << "    (#{term(source.fetch('output'))}) #{slot} [#{indices}] #{width} = true := #{Contracts::Lean::DECIDED}"
      else
        index = Integer(source.fetch("index"))
        lines << "theorem lookup_#{lines.size} : verifies [#{names}] [#{writes.join(', ')}]"
        lines << "    (#{term(source.fetch('output'))}) #{slot} (#{index}) = true := #{Contracts::Lean::DECIDED}"
      end
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  sig = File.join(output, "sig")
  entries = JSON.parse(File.read(File.join(sig, "evidence.json"))).fetch("emitted")
  conformance = JSON.parse(File.read(File.join(output, "runtime.json"))).fetch("indices")
  text = File.read(File.join(sig, "readers.rbs"))
  proof = IndexedCertificates.render(entries, conformance, text)
  File.write(File.join(output, "IndexedChecks.lean"), proof)
end

# frozen_string_literal: true

# Translate the raw trace and independently parsed declarations to shared
# numeric tokens. Lean checks membership of complete tuples, not subtyping.
require "json"
require "rbs"
require "digest"

module DSLProof
  def self.observed(rows)
    rows.filter_map do |r|
      values = r.fetch("args") + r.fetch("keywords").values
      next if r.fetch("block") || values.any? { _1["unsupported"] }
      raise unless r.fetch("effect") && r.fetch("returned")
      types = r["args"].map do |a|
        if a.key?("literal")
          a.fetch("literal")
        elsif a.key?("factory")
          "::#{a.fetch('type')}[singleton(::#{a.dig('factory', 'owner')})]"
        else
          "::#{a.fetch('type')}"
        end
      end
      keys = r["keywords"].map { |k, a| [k, a.fetch("literal")] }.sort
      [[r.fetch("receiver"), r.fetch("name")], types.shift, [types, keys]]
    end
  end

  def self.emitted(text)
    result = []
    RBS::Parser.parse_signature(text).last.each do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).each do |member|
        next if member.name == :initialize || member.name == :type
        raise unless member.kind == :singleton
        member.overloads.each do |overload|
          method = overload.method_type
          f = method.type
          raise "Unexpected call form" unless method.type_params.empty? && !method.block &&
            f.return_type.to_s == "void" && f.optional_positionals.empty? && !f.rest_positionals &&
            f.trailing_positionals.empty? && f.optional_keywords.empty? && !f.rest_keywords
          types = f.required_positionals.map { _1.type.to_s }
          keys = f.required_keywords.map { |k, p| [k.to_s, p.type.to_s] }.sort
          result << [[decl.name.to_s.delete_prefix("::"), member.name.to_s], types.shift, [types, keys]]
        end
      end
    end
    result
  end

  def self.render(before, after)
    symbols = {}
    encode = lambda { |row| row.map { |s| symbols[s] ||= symbols.size } }
    source = before.map(&encode)
    generated = after.map(&encode)
    key = ["Order", "attribute"]
    left = before.index { |method, name, _| method == key && name == ":customer_id" }
    right = before.index { |method, name, _| method == key && name == ":id" }
    m, a, b = source.fetch(left)
    _, c, d = source.fetch(right)
    spell = lambda { |rows| rows.map { "(#{_1.join(', ')})" }.join(", ") }
    proof = <<~LEAN
      import Commands
      open Sigfactory.Commands
      def observed : List Pattern := [#{spell.call(source)}]
      def emitted : List Pattern := [#{spell.call(generated)}]
      theorem samePatterns : ∀ p, p ∈ observed ↔ p ∈ emitted :=
        (exactPatterns _ _).mp (by decide)
      theorem swappedKey : independent observed (#{m}, #{a}, #{d}) ∧ (#{m}, #{a}, #{d}) ∉ observed :=
        mixed (b := #{b}) (c := #{c}) (by decide) (by decide) (by decide)
    LEAN
    [proof, symbols.keys]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  trace = JSON.parse(File.read("#{output}/dsl_trace.json"))
  text = File.read("#{output}/app/dsl.rbs")
  raise unless Digest::SHA256.hexdigest(text) == JSON.parse(File.read("#{output}/app/dsl.json")).fetch("sha256")
  proof, tokens = DSLProof.render(DSLProof.observed(trace), DSLProof.emitted(text))
  File.write("#{output}/app/CommandsShop.lean", proof)
  File.write("#{output}/app/command_tokens.json", JSON.pretty_generate(tokens))
end

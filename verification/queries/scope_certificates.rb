# frozen_string_literal: true

# Restrict the bridge to the return union and receiver of each callback.
# These tags describe capabilities under the observed model binding.
require "rbs"
require "json"

module ScopeCertificates
  def self.tags(proc_type, target)
    raise "Unsupported target" unless target.match?(/\A[A-Z]\w*\z/)
    receiver = RBS::Parser.parse_type("::ActiveRecord::Relation & ::#{target}::_ByPlacement")
    raise "Wrong receiver" unless proc_type.self_type == receiver
    type = proc_type.type
    raise "Unexpected owner argument" unless type.required_positionals.empty? && type.optional_positionals.empty? &&
      type.trailing_positionals.empty? && !type.rest_positionals && !type.rest_keywords &&
      type.required_keywords.empty? && type.optional_keywords.empty? && !proc_type.block
    type.return_type.types.map do |member|
      case member
      when RBS::Types::Intersection
        raise unless member == receiver
        ".relation"
      when RBS::Types::Bases::Nil then ".nilValue"
      when RBS::Types::Literal
        raise unless member.literal == false
        ".falseValue"
      else raise "Unexpected return"
      end
    end
  end

  def self.render(text, report)
    methods = RBS::Parser.parse_signature(text).last.flat_map do |decl|
      decl.members.grep(RBS::AST::Members::MethodDefinition).flat_map do |member|
        next [] unless member.kind == :singleton
        member.overloads.filter_map do |overload|
          args = overload.method_type.type.required_positionals
          next unless args.size == 2 && args.last.type.is_a?(RBS::Types::Proc)
          key = [decl.name.to_s.delete_prefix("::"), member.name.to_s, args.first.type.to_s]
          [key, args.last.type]
        end
      end
    end
    bindings = report.fetch("bindings").select { _1["receiver"] == "Customer" }
    raise unless bindings.size == 2 && methods.size == 2
    proofs = bindings.map.with_index do |b, i|
      key = [b.fetch("receiver"), b.fetch("macro"), ":#{b.fetch('association')}"]
      matching = methods.select { _1.first == key }
      raise unless matching.one?
      kinds = tags(matching.first.last, b.fetch("target"))
      <<~LEAN
        theorem callback_#{i} (result : Kind) :
            result ∈ ([#{kinds.join(', ')}] : List Kind) ↔ resolve .relation result = .relation :=
          Sigfactory.Scopes.exact _ (by decide) result
      LEAN
    end
    ["import Scopes", "open Sigfactory.Scopes", *proofs].join("\n")
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read("#{output}/scopes.json"))
  proof = ScopeCertificates.render(File.read("#{output}/scoped.rbs"), report)
  File.write("#{output}/ShopScopes.lean", proof)
end

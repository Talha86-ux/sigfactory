# frozen_string_literal: true

# Reparse generated declarations, including receiver kind and return type.
# Only numeric identifiers allocated here enter the Lean source.
require "rbs"
require "json"

module QueryCertificates
  def self.render(text, rows)
    cases = rows.select { _1["samples"] }.to_h { |row| [[row.fetch("via"), row.fetch("key").last], row] }
    ids = {}
    lines = ["import QueryBody", "open Sigfactory.QueryBody"]
    RBS::Parser.parse_signature(text).last.each do |decl|
      via, kind = { "::Order" => ["all", :singleton], "::Customer::_OrderQueries" => ["scope", :instance] }.fetch(decl.name.to_s)
      decl.members.each do |member|
        raise unless member.kind == kind && member.overloads.one?
        row = cases.delete([via, member.name.to_s]) or raise "Missing conformance"
        type = member.overloads.first.method_type
        fn = type.type
        raise unless !type.block && fn.return_type.to_s == "::ActiveRecord::Relation" && fn.required_positionals.one?
        raise if fn.rest_positionals || fn.rest_keywords || !fn.optional_positionals.empty? ||
                 !fn.trailing_positionals.empty? || !fn.required_keywords.empty? || !fn.optional_keywords.empty?
        input = fn.required_positionals.first.type
        declared = (input.is_a?(RBS::Types::Union) ? input.types : [input]).map do |literal|
          raise unless literal.is_a?(RBS::Types::Literal) && literal.literal.is_a?(Symbol)
          ids[literal.literal.to_s] ||= ids.size
        end
        observed = row.fetch("samples").map { ids[_1.fetch("symbol")] ||= ids.size }
        raise unless declared.size == observed.size && declared.uniq == declared
        lines << "theorem query_#{lines.size} (m x : Nat) (h : x ∈ #{declared}) : " \
                 "x ∈ #{observed} ∧ run m [some x] (fun _ => true) = .relation m := supported (by decide) m x h"
      end
    end
    raise unless cases.empty?
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  rows = JSON.parse(File.read("#{root}/query_conformance.json")).fetch("rows")
  File.write("#{root}/QueryChecks.lean", QueryCertificates.render(File.read("#{root}/queries.rbs"), rows))
end

# frozen_string_literal: true

# Link each position in the parsed RBS to the corresponding column,
# SQL observations and independent Lean nullability decision.
require "json"
require "rbs"

module JoinCertificates
  def self.bool(flag)
    raise unless [true, false].include?(flag)
    flag
  end

  def self.render(text, trace)
    decls = RBS::Parser.parse_signature(text).last.to_h { [_1.name.to_s, _1.members] }
    lines = ["import Joins", "open Sigfactory.Joins"]
    methods = %w[joins left_joins left_outer_joins]
    rows = trace.fetch("rows")
    raise unless rows.map { _1.values_at("method", "association") }.tally == methods.product(%w[customer coupon]).tally
    rows.each do |row|
      method, association = row.fetch_values("method", "association")
      outer = method != "joins"
      query = decls.fetch("::Order").find { _1.name.to_s == method && _1.kind == :singleton }
      arm = query.overloads.find { _1.method_type.type.required_positionals.first.type.to_s == ":#{association}" }
      relation, iface = arm.method_type.type.return_type.types
      raise unless relation.to_s == "::ActiveRecord::Relation"
      pluck = decls.fetch(iface.to_s).find { _1.name == :pluck }
      raise unless pluck.overloads.size == 5 && row.fetch("probes").size == 5
      pluck.overloads.zip(row.fetch("probes")).each do |overload, probe|
        fn = overload.method_type.type
        names = fn.required_positionals.map { _1.type.literal }
        raise unless names == probe.fetch("fields").map { _1.fetch("name") }
        raise unless fn.return_type.name.to_s == "::Array"
        item = fn.return_type.args.fetch(0)
        elements = item.is_a?(RBS::Types::Tuple) ? item.types : [item]
        raise unless elements.size == names.size
        elements.each_with_index do |elem, i|
          optional = elem.is_a?(RBS::Types::Optional)
          base = optional ? elem.type : elem
          tags = probe.fetch("tags").map { _1.fetch(i) }.uniq - ["NilClass"]
          raise unless tags.one?
          expected = "::#{tags.first}" + (tags.first.end_with?("::Id") ? "[::Integer]" : "")
          raise unless base.to_s == expected
          intrinsic = bool(probe.fetch("fields")[i].fetch("nullable"))
          target = !names.fetch(i).start_with?("orders.")
          lines << "theorem column_#{lines.size} : nullable #{outer} #{target} #{intrinsic} = #{optional} := by decide"
        end
      end
    end
    cases = trace.fetch("cases")
    raise unless cases.map { _1.values_at("method", "mode") }.tally == methods.product(%w[cold warm preloaded reset]).tally
    cases.each do |probe|
      outer = probe.fetch("method") != "joins"
      cached = %w[warm preloaded].include?(probe.fetch("mode"))
      raise unless cached == probe.fetch("cached")
      row = bool(probe.fetch("after_row"))
      raise unless probe.fetch("after_projection") == (row ? [nil] : [])
      present = bool(probe.fetch("present"))
      lines << "theorem deletion_#{lines.size} : emits #{outer} false = #{row} ∧ " \
               "lookup #{cached ? '(some true)' : 'none'} false = #{present} := by decide"
    end
    lines.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  trace = JSON.parse(File.read("#{root}/join_trace.json"))
  File.write("#{root}/JoinChecks.lean", JoinCertificates.render(File.read("#{root}/joined.rbs"), trace))
end

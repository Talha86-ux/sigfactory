# frozen_string_literal: true

# Confirm that every emitted single-key overload returns its own model.
# Lean checks whether nil is possible for that finder's normal return.
require "rbs"
require "json"
require_relative "../models/portable_schema"

module FinderCertificates
  def self.render(text, models, fixtures = {})
    decls = RBS::Parser.parse_signature(text).last
    targets = models.flat_map do |model|
      model.fetch("associations").filter_map { _1["target"] if PortableSchema.direct_collection?(_1.transform_keys(&:to_sym)) }
    end
    lines = ["import Finder", "open Sigfactory.Finder"]
    models.each do |model|
      name = model.fetch("owner")
      keys = model.fetch("columns").select { _1["type"] }.map { _1.fetch("name") }
      next if keys.empty?
      kinds = { "::#{name}" => :singleton }
      kinds["::#{name}::_Rows"] = :instance if targets.include?(name)
      kinds.each do |owner, kind|
        decl = decls.find { _1.name.to_s == owner }
        %i[find_by find_by!].each do |method|
          m = decl.members.find { _1.respond_to?(:name) && _1.name == method && _1.kind == kind }
          actual = m.overloads.map do |arm|
            fn = arm.method_type.type
            raise unless fn.required_keywords.size == 1 && fn.required_positionals.empty?
            result = fn.return_type
            optional = result.is_a?(RBS::Types::Optional)
            raise unless (optional ? result.type : result).to_s == "::#{name}"
            lines << "theorem finder_#{lines.size} : nullable #{method == :find_by!} = #{optional} := by decide"
            fn.required_keywords.keys.first.to_s
          end
          raise unless actual.tally == keys.tally
        end
      end
    end
    fixture_lines(decls, fixtures, lines)
    lines.join("\n") + "\n"
  end

  # Each fixture accessor has exactly the three arms that Finder.access
  # proves: one label, no label, and two or more labels.
  def self.fixture_lines(decls, fixtures, lines)
    return if fixtures.empty?
    members = decls.select { _1.name.to_s == "::ActiveSupport::TestCase" }.flat_map(&:members)
    fixtures.each do |name, set|
      member = members.find { _1.respond_to?(:name) && _1.name == name.to_sym && _1.kind == :instance }
      label = "(#{set.fetch('labels').map { ":#{_1}" }.join(' | ')} | ::String)"
      owner = "::#{set.fetch('owner')}"
      expected = ["(#{label}) -> #{owner}", "() -> ::Array[#{owner}]", "(#{label}, #{label}, *#{label}) -> ::Array[#{owner}]"]
      expected = expected.map { RBS::Parser.parse_method_type(_1).to_s }
      raise "Changed fixture accessor #{name}" unless member && member.overloads.map { _1.method_type.to_s } == expected
      lines << "theorem fixture_#{name}_one (all : List String) (label : String) : access all [label] = .single label := accessOne all label"
      lines << "theorem fixture_#{name}_none (all : List String) : access all [] = .many all := accessNone all"
      lines << "theorem fixture_#{name}_many (all : List String) (a b : String) (rest : List String) : access all (a :: b :: rest) = .many (a :: b :: rest) := accessMany all a b rest"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  root = ARGV.fetch(0)
  report = JSON.parse(File.read("#{root}/portable.json"))
  # The finders and fixture accessors that the flow contract wrote
  # (contracts/gems/activerecord/flow).
  File.write("#{root}/FinderChecks.lean", FinderCertificates.render(File.read("#{root}/contracts/flow/signature.rbs"), report.fetch("models"),
    report.dig("contracts", "flow", "fixtures") || {}))
end

# frozen_string_literal: true

# Check each declared skeleton method against the parameters its source
# gives. Lean's Skeleton.skeleton_arity carries the positional counts read
# from the RBS on one side and those read from the source on the other, so
# a certificate checks only when the two agree. Keywords are compared here.
require "json"
require "rbs"

module Pipeline
  module SkeletonCertificates
    # The source's positional counts, or nil where RBS cannot spell the
    # order and the skeleton takes any positionals instead.
    def self.source_arity(kinds)
      stage = 0
      counts = { "req" => 0, "opt" => 0, "rest" => 0 }
      kinds.each do |kind|
        next unless counts.key?(kind)
        order = { "req" => 0, "opt" => 1, "rest" => 2 }.fetch(kind)
        return nil if order < stage || (kind == "rest" && counts["rest"].positive?)
        stage = order
        counts[kind] += 1
      end
      counts
    end

    def self.render(text, report)
      lines = ["import Skeleton", "open Sigfactory.Skeleton"]
      members = RBS::Parser.parse_signature(text).last.each_with_object({}) do |decl, all|
        next unless decl.respond_to?(:members)
        decl.members.grep(RBS::AST::Members::MethodDefinition).each { all[[decl.name.to_s, _1.name.to_s, _1.kind == :singleton]] = _1 }
      end
      skipped = 0
      report.fetch("methods").each do |row|
        member = members.fetch(["::#{row.fetch('owner')}", row.fetch("name"), row.fetch("singleton")])
        raise "Unexpected overloads" unless member.overloads.one?
        fn = member.overloads.first.method_type.type
        counts = source_arity(row.fetch("parameters"))
        unless counts
          skipped += 1
          next
        end
        keywords = row.fetch("parameters").count { %w[key keyreq].include?(_1) }
        raise "Changed keywords of #{row}" unless fn.required_keywords.size + fn.optional_keywords.size == keywords ||
          fn.rest_keywords
        rest = fn.rest_positionals ? "true" : "false"
        lines << "theorem skeleton_#{lines.size} (n : Nat) : rbsAccepts (slots #{fn.required_positionals.size} " \
                 "#{fn.optional_positionals.size} #{rest}) n = rubyAccepts #{counts['req']} #{counts['opt']} " \
                 "#{counts['rest'].positive?} n := skeleton_arity #{counts['req']} #{counts['opt']} #{counts['rest'].positive?} n"
      end
      lines << "-- #{skipped} methods take any positionals: RBS cannot spell their order."
      lines
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("skeletons")
  lines = Pipeline::SkeletonCertificates.render(File.read(File.join(output, "application_surface.rbs")), report)
  File.write(File.join(output, "SkeletonChecks.lean"), lines.join("\n") + "\n")
end

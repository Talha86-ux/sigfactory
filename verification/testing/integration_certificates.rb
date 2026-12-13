# frozen_string_literal: true

require "json"
require "rbs"

module IntegrationCertificates
  KINDS = { "::Integer" => ".integer", "true" => ".success", "nil" => ".nil",
    "::Nokogiri::XML::NodeSet" => ".nodes" }.freeze
  METHODS = { get: ".request", post: ".request", assert_response: ".responseAssertion", assert_select: ".selection" }.freeze

  def self.kinds(type)
    alternatives = case type
                   when RBS::Types::Optional then [type.type.to_s, "nil"]
                   when RBS::Types::Union then type.types.map(&:to_s)
                   else [type.to_s]
                   end
    "[" + alternatives.map { KINDS.fetch(_1) }.join(", ") + "]"
  end

  def self.render(text)
    definitions = RBS::Parser.parse_signature(text).last
    methods = definitions.grep(RBS::AST::Declarations::Class).
      select { _1.name.to_s == "::ActionDispatch::IntegrationTest" }.
      flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).group_by(&:name)
    METHODS.flat_map do |name, operation|
      candidates = methods.fetch(name)
      raise "Unexpected integration overloads" unless candidates.one?
      # Each overload, positional or keyword, must return what the model admits.
      candidates.first.overloads.each_with_index.map do |overload, index|
        "theorem integrated_#{name}_#{index} : covers #{operation} #{kinds(overload.method_type.type.return_type)} = true := by decide"
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("integration")
  lines = ["import Integration", "open Sigfactory.Integration"]
  lines.concat(IntegrationCertificates.render(File.read(File.join(output, "integrated.rbs")))) if report["sources"]
  File.write(File.join(output, "IntegrationChecks.lean"), lines.join("\n") + "\n")
end

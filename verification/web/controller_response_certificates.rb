# frozen_string_literal: true

require "json"
require "rbs"

module ControllerResponseCertificates
  RETURN_KINDS = { "::Integer" => "ReturnKind.integer", "true" => "ReturnKind.affirmative" }.freeze

  def self.method(declarations, owner, name)
    classes = declarations.grep(RBS::AST::Declarations::Class).select { _1.name.to_s == "::#{owner}" }
    methods = classes.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).select { _1.name.to_s == name && _1.kind == :instance }
    raise "Ambiguous response method" unless methods.one? && methods.first.overloads.one?
    methods.first
  end

  def self.render(report, signature)
    declarations = RBS::Parser.parse_signature(signature).last
    rows = report.fetch("wrappers")
    head = report.fetch("observations").fetch("head")
    raise "Changed head observation" unless head == { "result" => true, "status" => 204, "double_render" => true }
    observations = report.fetch("observations")
    raise "Changed response collection behavior" unless observations.fetch("no_block").nil? && observations.fetch("unknown_format") &&
      observations.fetch("duplicate") == true
    formats = observations.fetch("formats")
    expected = { "html" => "ReturnKind.integer", "turbo_stream" => "ReturnKind.affirmative" }
    observed = formats.map do |format, row|
      kind = case row.fetch("result")
             when Integer then "ReturnKind.integer"
             when TrueClass then "ReturnKind.affirmative"
             else raise "Unexpected observed return value"
             end
      raise "Unknown observed format" unless expected.key?(format) && row.fetch("selected") == format
      model = expected.map { |name, value| "(#{name.dump}, #{value})" }
      "theorem observed_#{format} : choose #{format.dump} [#{model.join(', ')}] = some #{kind} := by decide"
    end
    if report["controller"]
      method = method(declarations, "ActionController::Base", "head")
      raise "Changed head return" unless method.overloads.first.method_type.type.return_type.to_s == "true"
    end
    observed + rows.each_with_index.map do |row, index|
      definition = method(declarations, row.fetch("owner"), row.fetch("method"))
      visibility = (definition.visibility || :public).to_s
      raise "Changed wrapper visibility" unless visibility == row.fetch("visibility")
      type = definition.overloads.first.method_type.type.return_type
      kinds = type.is_a?(RBS::Types::Union) ? type.types : [type]
      actual = kinds.map { RETURN_KINDS.fetch(_1.to_s) }
      if row["arms"]
        arms = row.fetch("arms").map do |arm|
          format = arm.fetch("format")
          raise "Missing observed format" unless format.match?(/\A[a-z_]+\z/) && formats.key?(format)
          "(#{format.dump}, #{RETURN_KINDS.fetch(arm.fetch('kind'))})"
        end
        "theorem wrapper_#{index} : covers [#{arms.join(', ')}] [#{actual.join(', ')}] = true := by decide"
      else
        "theorem wrapper_#{index} : [#{actual.join(', ')}] = [ReturnKind.affirmative] := rfl"
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  report = JSON.parse(File.read(File.join(output, "portable.json"))).fetch("controller_responses")
  lines = ["import ControllerResponse", "open Sigfactory.ControllerResponse"]
  lines.concat(ControllerResponseCertificates.render(report, File.read(File.join(output, "controller_responses.rbs")))) if report["observations"]
  File.write(File.join(output, "ControllerResponseChecks.lean"), lines.join("\n") + "\n")
end

# frozen_string_literal: true

require "json"
require "rbs"

module RouteCertificates
  PATH_PARAMETER = "::String | ::Integer | ::ActionDispatch::Routing::_PathParameter"
  FORMAT = "(::String | ::Symbol)?"

  def self.names(values)
    "[" + values.map { name(_1) }.join(", ") + "]"
  end

  def self.helper(row)
    "(#{name(row.fetch('name'))}, #{names(row.fetch('required'))}, #{row.fetch('format_segment')})"
  end

  def self.name(value)
    raise "Invalid route name" unless value.match?(/\A[a-z_]\w*\z/)
    value.dump
  end

  def self.actions(row)
    names(row.fetch("options").fetch("only"))
  end

  def self.rules(rows)
    rows.flat_map do |row|
      case row.fetch("operation")
      when "root" then ['[("root_path", [], false)]']
      when "get" then ["[(#{name(row.fetch('name') + '_path')}, [], true)]"]
      when "resources"
        plural = name(row.fetch("name"))
        ["plural #{plural} #{actions(row)}", *row.fetch("nested").flat_map do |child|
          case child.fetch("operation")
          when "member"
            child.fetch("nested").map { "[member #{plural} #{name(_1.fetch('name'))}]" }
          when "resource" then ["nested #{plural} #{name(child.fetch('name'))} #{actions(child)}"]
          else raise "Unsupported nested operation"
          end
        end]
      else raise "Unknown route operation"
      end
    end
  end

  def self.shape(annotation, query_keys, order = [])
    fn = annotation.type
    raise "Changed route return" unless fn.return_type.to_s == "::String"
    raise "Unsupported route parameter shape" if annotation.block || annotation.type_params.any? ||
      fn.forwarding || fn.rest_positionals || fn.rest_keywords || fn.trailing_positionals.any?
    valid = fn.required_positionals.all? { _1.type.to_s == PATH_PARAMETER } &&
      fn.optional_positionals.size <= 1 && fn.optional_positionals.all? { _1.type.to_s == FORMAT } &&
      fn.required_keywords.all? { |key, param| param.type.to_s == (key == :format ? FORMAT : PATH_PARAMETER) } &&
      fn.optional_keywords.all? { |key, param| { anchor: "::String?", format: FORMAT }.fetch(key) { "::String" if query_keys.include?(key.to_s) } == param.type.to_s }
    raise "Changed route parameter types" unless valid
    # A keyword set has no order; list it in the route's key order, which the
    # model keeps, so a nested route compares key for key.
    needed = names(fn.required_keywords.keys.map(&:to_s).sort_by { [order.index(_1) || order.size, _1] })
    keys = fn.optional_keywords.keys.map(&:to_s)
    optional = names((%w[anchor format] & keys) + (keys - %w[anchor format]).sort)
    "(#{fn.required_positionals.length}, #{fn.optional_positionals.any?}, #{needed}, #{optional})"
  end

  def self.render(report, text)
    definitions = RBS::Parser.parse_signature(text).last
    rows = report.fetch("helpers")
    checks = report.fetch("roots").each_with_index.flat_map do |root, index|
      klasses = definitions.select { _1.is_a?(RBS::AST::Declarations::Class) && _1.name.to_s == "::#{root}" }
      methods = klasses.flat_map(&:members).grep(RBS::AST::Members::MethodDefinition).select { _1.kind == :instance }.group_by(&:name)
      rows.each_with_index.map do |row, route_index|
        declarations = methods.fetch(row.fetch("name").to_sym)
        raise "Duplicate route declarations" unless declarations.one?
        query = row.fetch("query_keys")
        actual = declarations.first.overloads.map { shape(_1.method_type, query, row.fetch("required")) }
        "theorem verified_signature_#{index}_#{route_index} : sameCases (shapes #{helper(row)} #{names(query)}) [#{actual.join(', ')}] = true := by decide"
      end
    end
    verify_observation(report.fetch("observation")) + checks
  end

  def self.verify_observation(observation)
    # Helpers drawn from the app's own block have no rules to derive them
    # from; only their signatures are checked against the model.
    return [] unless observation["rows"]
    source = rules(observation.fetch("rows"))
    observed = observation.fetch("paths").map { helper(_1) }
    # Since Lean 4.36 the elaborator does not reduce the String appends that
    # build helper names from rules; the kernel does, with no new axiom.
    ["theorem verified_routes : sameCases (#{source.join(' ++ ')}) [#{observed.join(', ')}] = true := by decide +kernel"]
  end
end

if $PROGRAM_NAME == __FILE__
  output = ARGV.fetch(0)
  portable = JSON.parse(File.read(File.join(output, "portable.json")))
  report = portable.fetch("routes")
  lines = ["import Routes", "open Sigfactory.Routes"]
  # The path helpers that integration tests inherit are in the
  # signature of the integration contract, which it writes whether it
  # adds lines or not; a run that stopped before it has the routes alone.
  signatures = File.join(output, "contracts", "integration", "signature.rbs")
  signatures = File.join(output, "routed.rbs") unless File.file?(signatures)
  if report["helpers"]
    roots = report.fetch("roots")
    roots += ["ActionDispatch::IntegrationTest"] if portable.fetch("contracts").fetch("integration").fetch("inherited_paths", 0).positive?
    lines.concat(RouteCertificates.render(report.merge("roots" => roots), File.read(signatures)))
  elsif report["observation"]
    lines.concat(RouteCertificates.verify_observation(report.fetch("observation")))
  end
  File.write(File.join(output, "RouteChecks.lean"), lines.join("\n") + "\n")
end

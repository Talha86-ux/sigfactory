# frozen_string_literal: true

require_relative "portable_routes"
require_relative "../dependencies/dependency_composition"

module PortableIncludedRoutes
  MACROS = %i[include prepend extend class_eval module_eval define_method remove_method undef_method
    alias_method private protected private_class_method delegate delegate_missing_to].freeze

  def self.inclusion?(call)
    args = call.arguments&.arguments
    call.name == :include && !call.receiver && !call.block && args&.one? &&
      args.first.slice.delete_prefix("::") == "Rails.application.routes.url_helpers"
  end

  def self.assignment_constructor(body)
    definitions = body.grep(Prism::DefNode)
    return if definitions.any? { _1.name == :new && _1.receiver }
    return if body.any? { _1.is_a?(Prism::SingletonClassNode) }
    return if body.grep(Prism::AliasMethodNode).any? { PortableSchema.literal(_1.new_name) == "initialize" }
    constructors = definitions.select { _1.name == :initialize && !_1.receiver }
    return unless constructors.one?
    constructor = constructors.first
    parameters = constructor.parameters
    return unless parameters&.compact_child_nodes&.one?
    argument = parameters.requireds.first
    return unless argument.is_a?(Prism::RequiredParameterNode)
    return unless constructor.body.is_a?(Prism::StatementsNode) && constructor.body.body.one?
    assignment = constructor.body.body.first
    return unless assignment.is_a?(Prism::InstanceVariableWriteNode)
    value = assignment.value
    return unless value.is_a?(Prism::LocalVariableReadNode) && value.depth.zero? && value.name == argument.name
    { line: constructor.location.start_line, argument: argument.name.to_s, slot: assignment.name.to_s }
  end

  def self.scan(files, helpers, signature)
    supported = helpers.select { _1["included"] }
    return [] if supported.empty?
    declared = DependencyComposition.methods(DependencyComposition.declarations(signature))
    sources = files.select { |path, _| path.start_with?("app/", "lib/") }
    PortableSchema.model_nodes(sources).filter_map do |owner, definitions|
      next unless definitions.one?
      path, klass = definitions.first
      next unless !klass.superclass || %w[Object ::Object].include?(klass.superclass.slice)
      next unless klass.body.is_a?(Prism::StatementsNode)
      body = klass.body.body
      calls = body.grep(Prism::CallNode)
      inclusion = calls.select { inclusion?(_1) }
      next unless inclusion.one?
      next if (calls - inclusion).any? { MACROS.include?(_1.name) }
      next if body.grep(Prism::ConstantWriteNode).any? { _1.name == :Rails }
      next if body.any? { _1.is_a?(Prism::UndefNode) }
      nested_constants = body.grep(Prism::ClassNode) + body.grep(Prism::ModuleNode)
      next if nested_constants.any? { _1.constant_path.slice == "Rails" }
      local = body.grep(Prism::DefNode).reject(&:receiver).map { _1.name.to_s }
      local += body.grep(Prism::AliasMethodNode).filter_map { PortableSchema.literal(_1.new_name) }
      local += calls.select { %i[attr attr_reader attr_accessor].include?(_1.name) }
        .flat_map { (_1.arguments&.arguments || []).filter_map { |arg| PortableSchema.literal(arg) } }
      added = supported.filter_map do |helper|
        name = helper.fetch("name")
        name unless local.include?(name) || declared.key?(["::#{owner}", :instance, name])
      end
      next if added.empty?
      row = { owner:, path:, line: inclusion.first.location.start_line,
        source_sha256: Digest::SHA256.hexdigest(sources.fetch(path)), methods: added }
      unless declared.key?(["::#{owner}", :instance, "initialize"]) || declared.key?(["::#{owner}", :singleton, "new"])
        constructor = assignment_constructor(body)
        row[:constructor] = constructor if constructor
      end
      row
    end
  end

  def self.members(rows, paths)
    helpers = paths.to_h { [_1.fetch("name"), _1] }
    rows.map do |row|
      definitions = row.fetch(:methods).map do |name|
        "  def #{name}: #{PortableRoutes.overloads(helpers.fetch(name)).join("\n    | ")}\n"
      end
      definitions << "  def initialize: (top) -> void\n" if row[:constructor]
      "class ::#{row.fetch(:owner)}\n#{definitions.join}end\n"
    end.join
  end

  def self.probe(signature, report)
    row = report.fetch(:included_routes, []).first
    return { accepted: 0, rejected: 0 } unless row
    name = row.fetch(:methods).first
    helper = report.fetch(:paths).find { _1.fetch("name") == name }
    parameters = Array.new(helper.fetch("required").size, '"marker"').join(", ")
    owner = "::#{row.fetch(:owner)}"
    ruby = <<~RUBY
      class SigfactoryIncludedRouteProbe < #{owner}
        def valid = #{name}(#{parameters})
        def wrong_result = #{name}(#{parameters})
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryIncludedRouteProbe < #{owner}
        def valid: () -> ::String
        def wrong_result: () -> ::Integer
      end
    RBS
    expected = [[3, "Ruby::MethodBodyTypeMismatch"]]
    if row[:constructor]
      ruby << "class SigfactoryIncludedRouteProbe\n  def construct = #{owner}.new(nil)\n  def missing = #{owner}.new\nend\n"
      rbs << "class SigfactoryIncludedRouteProbe\n  def construct: () -> #{owner}\n  def missing: () -> void\nend\n"
      expected << [7, "Ruby::InsufficientPositionalArguments"]
    end
    actual = Portable.measure({ "app/included_route_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    raise "Unexpected included route diagnostics #{actual}" unless actual.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: expected.size, rejected: expected.size }
  end
end

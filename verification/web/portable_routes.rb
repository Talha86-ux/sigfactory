# frozen_string_literal: true

require_relative "portable_route_plan"

module PortableRoutes
  PATH_ARGUMENT = "(::String | ::Integer | ::ActionDispatch::Routing::_PathParameter)"
  FORMAT_ARGUMENT = "(::String | ::Symbol)?"

  def self.overloads(helper)
    required = helper.fetch("required")
    valid_keys = required.all? { |key| key.match?(PortableRoutePlan::IDENT) && !%w[format anchor].include?(key) }
    raise "Invalid path keywords" unless required.uniq == required && valid_keys
    positional = Array.new(required.size, PATH_ARGUMENT)
    query_keys = helper.fetch("query_keys")
    unless query_keys.uniq == query_keys && query_keys.all? { |key| PortableRouteQueries::KEY.match?(key) } &&
        (query_keys & (required + %w[format anchor])).empty?
      raise "Invalid query keywords"
    end
    options = ["?anchor: ::String?", *query_keys.map { |key| "?#{key}: ::String" }]
    format = "format: #{FORMAT_ARGUMENT}"
    base = positional + (helper.fetch("format_segment") ? ["?#{FORMAT_ARGUMENT}"] : []) + options
    overloads = [base, positional + [format] + options]
    if required.any?
      keywords = required.map { |key| "#{key}: #{PATH_ARGUMENT}" }
      overloads << keywords + ["?#{format}"] + options
    end
    overloads.map { "(#{_1.join(', ')}) -> ::String" }
  end

  def self.model_parameter(files, models)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/models/") })
    models.filter_map do |model|
      entries = groups[model[:owner]]
      next unless entries.one?
      path, klass = entries.first
      methods = (klass.body&.body || []).grep(Prism::DefNode).select { _1.name == :to_param && !_1.receiver }
      next unless methods.one?
      method = methods.first
      next unless !method.parameters && method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
      read = method.body.body.first
      next unless PortableReturns.direct(read)
      field = model[:columns].find { _1[:name] == read.name.to_s && _1[:type] == "::String?" }
      next unless field
      { owner: model[:owner], field: field[:name], path:, line: method.location.start_line }
    end
  end

  def self.helper_signatures(files, controllers, paths)
    classes = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") })
    declared = controllers.flat_map do |row|
      klass = classes.fetch(row[:owner]).first.last
      (klass.body&.body || []).grep(Prism::DefNode).map { _1.name.to_s }
    end
    paths.reject { declared.include?(_1.fetch("name")) }
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:helpers]
    parent = report.fetch(:roots).first
    ruby = ["class RailscanRouteProbe < ::#{parent}"]
    rbs = [ruby.first]
    expected = []
    accepted = 0
    report.fetch(:helpers).each_with_index do |helper, index|
      method = helper.fetch("name")
      keys = helper.fetch("required")
      positional = Array.new(keys.size, '"marker"')
      keyword = keys.map { |key| "#{key}: \"marker\"" }
      cases = {
        positional: positional, named_format: positional + ["format: :json", 'anchor: "note"'],
        no_format: positional + ["format: nil"], keyword: keyword + ["format: :json"],
        misplaced: helper.fetch("format_segment") ? nil : positional + [":json"],
        suffix: helper.fetch("format_segment") ? positional + [":json"] : nil,
        missing: keys.any? ? ["format: :json"] : nil
      }
      helper.fetch("query_keys").each_with_index do |key, query_index|
        cases[:"query_#{query_index}"] = positional + ["#{key}: \"marker\"", "format: :json"]
        cases[:"wrong_query_#{query_index}"] = positional + ["#{key}: Object.new"]
      end
      cases.each do |kind, arguments|
        next unless arguments
        name = "probe_#{index}_#{kind}"
        ruby << "  def #{name} = #{method}(#{arguments.join(', ')})"
        rbs << "  def #{name}: () -> ::String"
        if %i[misplaced missing].include?(kind)
          expected << [ruby.size, "Ruby::UnresolvedOverloading"]
        elsif kind.to_s.start_with?("wrong_query_")
          expected << [ruby.size, "Ruby::ArgumentTypeMismatch"]
        else
          accepted += 1
        end
      end
    end
    ruby << "end"
    rbs << "end"
    diagnostics = Portable.measure({ "app/railscan_route_probe.rb" => ruby.join("\n") }, signature + rbs.join("\n"))[:diagnostics]
    actual = diagnostics.map { _1.values_at(:line, :id) }.sort
    raise "Unexpected route probe diagnostics #{actual}" unless actual == expected
    { accepted:, rejected: expected.size }
  end

  # Active Record's own to_param: nil without an id, else a String. Rails 8.2
  # stringifies a single key directly; both versions join a composite key.
  DEFAULT_PARAMETER = { "activerecord" => { "lib/active_record/integration.rb" => [
    "def to_param", "return unless id",
    ["Array(id).join(self.class.param_delimiter)", "when Integer then id.to_s"],
    ["Array(id).join(self.class.param_delimiter)", "when String then id.dup"],
    ["Array(id).join(self.class.param_delimiter)", "else Array(id).join(self.class.param_delimiter)"]
  ] } }.freeze

  REPLACES_PARAMETER = [/\bdef\s+(?:self\.)?(?:to_param|id)\b/, /define_method\(?\s*:(?:to_param|id)\b/,
    /^\s*to_param\b/, /alias_attribute\s*\(?\s*:id\b/].freeze

  # Models that keep Active Record's to_param: no file of the app defines
  # to_param or id, so no model or concern of the app replaces either.
  def self.default_parameters(files, models, lock, cache)
    return [] unless cache && PortableParameters.sources(lock, cache, files: DEFAULT_PARAMETER)
    replaced = files.values.any? { REPLACES_PARAMETER.any?(&_1.method(:match?)) }
    return [] if replaced
    models.map { { owner: _1[:owner] } }
  end

  def self.render(root, files, report, output, text, cache = nil)
    runtime_path = File.join(output, "route_observations.json")
    return [text, { unresolved: "no route replay" }] unless File.file?(runtime_path)
    observation = JSON.parse(File.read(runtime_path))
    return [text, { unresolved: observation["unresolved"] }] if observation["unresolved"]
    expected = PortableRoutePlan.scan(File.binread(File.join(root, "config/routes.rb")))
    raise "Different route plan" unless JSON.parse(JSON.generate(expected)) == observation.fetch("rows") &&
      Digest::SHA256.file(File.join(root, "config/routes.rb")).hexdigest == observation.fetch("digest") &&
      report.fetch(:lock) == observation.fetch("lock")
    expected_queries = PortableRouteQueries.call_sites(files)
    raise "Different route query candidates" unless JSON.parse(JSON.generate(expected_queries)) == observation.fetch("query_candidates")
    controllers = report.fetch(:parameters).fetch(:controllers)
    return [text, { unresolved: "no verified controller ancestry", observation: }] unless report[:parameters][:sources]
    helpers = helper_signatures(files, controllers, observation.fetch("paths"))
    return [text, { unresolved: "no inferred helpers", observation: }] if helpers.empty?
    models = model_parameter(files, report.fetch(:models))
    defaults = default_parameters(files, report.fetch(:models), File.binread(File.join(root, "Gemfile.lock")), cache)
    rbs = +<<~RBS
      module ::ActionDispatch::Routing
        interface _PathParameter
          def to_param: () -> ::String?
        end
      end
    RBS
    (models + defaults).each do |model|
      rbs << "class ::#{model[:owner]}\n  def to_param: () -> ::String?\nend\n"
    end
    controller_roots = controllers.select { _1[:parent] == "ActionController::Base" }
    controller_roots.each do |row|
      rbs << "class ::#{row[:owner]}\n"
      helpers.each do |helper|
        method = helper.fetch("name")
        raise "Unexpected helper name" unless method.match?(/\A[a-z_]\w*_path\z/)
        rbs << "  def #{method}: #{overloads(helper).join("\n           | ")}\n"
      end
      rbs << "end\n"
    end
    result = { roots: controller_roots.map { _1[:owner] }, helpers:, models:, default_parameters: defaults, observation:,
      assumptions: ["standard Rails inflector and draw context", "controller receives the app's routes",
        "standard path helper options on normal return", "no custom helper replacement",
        *("no gem replaces Active Record's to_param" if defaults.any?)] }
    [text + rbs, result]
  end
end

# frozen_string_literal: true

require "json"
require_relative "portable_route_queries"

module PortableRoutePlan
  OBSERVED_BY = %w[route_plan_conformance].freeze
  IDENT = /\A[a-z_]\w*\z/
  ACTIONS = %w[index create new show edit update destroy].freeze
  SOURCE_MARKERS = {
    "lib/action_dispatch/routing/mapper.rb" => ["def resources(*resources, concerns: nil, **options, &block)", "def member(&block)"],
    "lib/action_dispatch/routing/route_set.rb" => ['path_name = :"#{name}_path"', "@arg_size       = @required_parts.size", "value = args[i].to_param"]
  }.freeze

  def self.symbol(node)
    node.unescaped if node.is_a?(Prism::SymbolNode) && IDENT.match?(node.unescaped)
  end

  def self.literal_path(node)
    node.unescaped if node.is_a?(Prism::StringNode) && node.unescaped.match?(/\A[a-z_][a-z_0-9-]*\z/)
  end

  def self.action(node)
    node.unescaped if node.is_a?(Prism::StringNode) && node.unescaped.match?(/\A[a-z_][a-z_0-9\/]*#[a-z_]\w*\z/)
  end

  def self.children(call, level)
    block = call.block
    return [] unless block
    return unless block.is_a?(Prism::BlockNode) && !block.parameters && block.body.is_a?(Prism::StatementsNode)
    rows = block.body.body.map { parse_call(_1, level) }
    rows if rows.none?(&:nil?)
  end

  def self.pairs(node)
    return unless node.is_a?(Prism::KeywordHashNode) && node.elements.all? { _1.is_a?(Prism::AssocNode) }
    node.elements
  end

  def self.resource(call, args, level)
    return unless (call.name == :resources && level == :root) || (call.name == :resource && level == :resources)
    return unless args.size == 2
    name = symbol(args.first) or return
    return if call.name == :resources && (!name.end_with?("s") || name.length == 1)
    params = pairs(args.last) or return
    options = {}
    params.each do |pair|
      key = symbol(pair.key)
      return if options.key?(key)
      case key
      when "path"
        options[key] = literal_path(pair.value) or return
      when "only"
        values = pair.value.is_a?(Prism::ArrayNode) ? pair.value.elements : [pair.value]
        list = values.map { symbol(_1) }
        allowed = call.name == :resource ? ACTIONS - ["index"] : ACTIONS
        return if list.empty? || !(list - allowed).empty?
        options[key] = list
      else
        return
      end
    end
    return unless options.key?("only")
    nested = children(call, call.name) or return
    { operation: call.name, name:, options:, nested:, line: call.location.start_line }
  end

  def self.parse_call(call, level)
    return unless call.is_a?(Prism::CallNode) && !call.receiver && !call.safe_navigation?
    args = call.arguments&.arguments || []
    case call.name
    when :resources, :resource
      resource(call, args, level)
    when :root
      target = action(args.first)
      { operation: :root, target:, line: call.location.start_line } if level == :root && args.one? && !call.block && target
    when :get
      return unless level == :root && args.one? && !call.block
      params = pairs(args.first)
      return unless params&.size == 2
      endpoint = params.find { literal_path(_1.key) }
      naming = params.find { symbol(_1.key) == "as" }
      return unless endpoint && naming && (target = action(endpoint.value)) && (name = symbol(naming.value))
      { operation: :get, name:, path: literal_path(endpoint.key), target:, line: call.location.start_line }
    when :member
      return unless level == :resources && args.empty? && call.block
      nested = children(call, :member) or return
      { operation: :member, nested:, line: call.location.start_line }
    when :post
      name = symbol(args.first)
      { operation: :post, name:, line: call.location.start_line } if level == :member && args.one? && !call.block && name
    end
  end

  APPLICATION_ROUTES = /\A(?:Rails\.application|(?:::)?[A-Z]\w*(?:::[A-Z]\w*)*::Application)\.routes\z/

  # A file a routes file loads before it draws, such as a mounted engine's,
  # named by a plain string. The conformance loads the same files.
  def self.required(node)
    return unless node.is_a?(Prism::CallNode) && node.name == :require && !node.receiver && !node.block
    args = node.arguments&.arguments || []
    args.first.unescaped if args.one? && args.first.is_a?(Prism::StringNode) && args.first.unescaped.match?(%r{\A[a-z_][\w/-]*\z})
  end

  def self.draw(source)
    *loads, draw = PortableSchema.parse(source)
    return unless draw && loads.all? { required(_1) }
    draw if draw.is_a?(Prism::CallNode) && draw.name == :draw && !draw.safe_navigation? &&
            APPLICATION_ROUTES.match?(draw.receiver&.slice.to_s) && !draw.arguments && draw.block.is_a?(Prism::BlockNode) &&
            !draw.block.parameters && draw.block.body.is_a?(Prism::StatementsNode)
  end

  # The application class a draw names, when it does not go through
  # Rails.application. The conformance checks that the booted app is that class.
  def self.application(source)
    receiver = draw(source)&.receiver&.slice.to_s
    receiver.delete_prefix("::").delete_suffix(".routes") unless receiver.start_with?("Rails.application")
  end

  def self.requires(source)
    PortableSchema.parse(source)[0...-1].map { required(_1) }
  end

  def self.scan(source)
    draw = draw(source) or return
    rows = children(draw, :root)
    rows unless rows&.empty?
  end

  # The body of the draw block, for a conformance that draws the app's own routes
  # where the rules above do not derive them.
  def self.body(source)
    statements = draw(source)&.block&.body or return
    { text: statements.slice, line: statements.location.start_line, requires: requires(source),
      **(application(source) ? { application: application(source) } : {}) }
  end

  def self.build(root, cache)
    path = File.join(root, "config/routes.rb")
    return { unresolved: "missing routes" } unless File.file?(path) && File.realpath(path).start_with?(root + "/")
    source = File.binread(path)
    rows = scan(source)
    body = body(source) unless rows
    return { unresolved: "unsupported route declaration" } unless rows || body
    lock = File.binread(File.join(root, "Gemfile.lock"))
    gem = Inventory.packages(lock, cache).find { _1[:name] == "actionpack" }
    return { unresolved: "missing Action Pack archive" } unless gem && gem[:sha256]
    evidence = {}
    Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |file, entry|
      markers = SOURCE_MARKERS[file] or next
      evidence[file] = PortableParameters.source_evidence(file, entry.read, markers, gem[:id])
    end
    return { unresolved: "changed mapper or route helper implementation" } unless SOURCE_MARKERS.keys.all? { evidence[_1] }
    query_candidates = PortableRouteQueries.call_sites(PortableRouteQueries.files(root))
    { gem: gem[:id], lock: Digest::SHA256.hexdigest(lock), digest: Digest::SHA256.hexdigest(source),
      rows:, evidence:, query_candidates:, **(body ? { body: } : {}) }
  end
end

if $PROGRAM_NAME == __FILE__
  root, cache = ARGV
  puts JSON.pretty_generate(PortableRoutePlan.build(File.realpath(root), cache))
end

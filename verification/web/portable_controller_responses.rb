# frozen_string_literal: true

require_relative "portable_parameters"

module PortableControllerResponses
  OBSERVED_BY = %w[controller_response_conformance].freeze
  MARKERS = { "actionpack" => {
    "lib/action_controller/base.rb" => ["include ConditionalGet", "include MimeResponds"],
    "lib/action_controller/metal/conditional_get.rb" => ["include Head"],
    "lib/action_controller/metal/head.rb" => ["def head(status, options = nil)", "raise ::AbstractController::DoubleRenderError if response_body",
      "self.status = status", 'self.response_body = ""', "true"],
    "lib/action_controller/metal/mime_responds.rb" => [
      ["def respond_to(*mimes)", "def respond_to(*mimes, &block)"], "if format = collector.negotiate_format(request)", "response = collector.response",
      "response.call if response", "raise ActionController::UnknownFormat", "@responses[mime_type] ||= if block_given?",
      "elsif response.nil? || response.arity == 0 # `format.html` - just a format, call its block"
    ],
    "lib/action_dispatch/http/mime_negotiation.rb" => ["def negotiate_mime(order)", "return priority", "order.include?(Mime::ALL) ? format : nil"],
    "lib/abstract_controller/collector.rb" => ['def #{sym}(...)', 'custom(Mime[:#{sym}], ...)']
  } }.freeze

  TURBO = { "turbo-rails" => { "lib/turbo/engine.rb" => ['Mime::Type.register "text/vnd.turbo-stream.html", :turbo_stream'] } }.freeze
  STATUSES = %w[ok created accepted no_content not_modified].freeze

  def self.plan(lock, cache)
    sources = PortableParameters.sources(lock, cache, files: MARKERS)
    return { unresolved: "missing matching head or respond_to sources" } unless sources
    { lock: Digest::SHA256.hexdigest(lock), sources:, turbo: PortableParameters.sources(lock, cache, files: TURBO) }
  end

  def self.call?(node, name)
    node.is_a?(Prism::CallNode) && !node.receiver && node.name == name && !node.block && !node.safe_navigation?
  end

  def self.single_body(node)
    return unless node&.body.is_a?(Prism::StatementsNode) && node.body.body.one?
    node.body.body.first
  end

  def self.path_helper?(node, helpers)
    return false unless node.is_a?(Prism::CallNode) && helpers.include?(node.name.to_s) && call?(node, node.name)
    (node.arguments&.arguments || []).all? do |arg|
      arg.is_a?(Prism::InstanceVariableReadNode) || arg.is_a?(Prism::LocalVariableReadNode) ||
        arg.is_a?(Prism::StringNode) || arg.is_a?(Prism::IntegerNode)
    end
  end

  def self.leaf(call, helpers)
    return unless call.is_a?(Prism::CallNode) && call.arguments&.arguments&.one?
    arg = call.arguments.arguments.first
    if call?(call, :head) && (arg.is_a?(Prism::IntegerNode) || (arg.is_a?(Prism::SymbolNode) && STATUSES.include?(arg.unescaped)))
      "true"
    elsif helpers && call?(call, :redirect_to) &&
        (arg.is_a?(Prism::StringNode) || path_helper?(arg, helpers))
      "::Integer"
    end
  end

  def self.arms(call, formats, helpers)
    return unless call.is_a?(Prism::CallNode) && call.name == :respond_to && !call.receiver && !call.arguments
    block = call.block
    return unless block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode) && block.parameters.is_a?(Prism::BlockParametersNode)
    parameters = block.parameters.parameters
    args = parameters&.compact_child_nodes || []
    return unless args.one? && args.first.is_a?(Prism::RequiredParameterNode) && block.parameters.locals.empty?
    variable = args.first.name
    rows = block.body.body.map do |branch|
      return unless branch.is_a?(Prism::CallNode) && !branch.arguments && !branch.safe_navigation? &&
        branch.receiver.is_a?(Prism::LocalVariableReadNode) && branch.receiver.name == variable
      name = branch.name.to_s
      return unless formats.include?(name) && branch.block.is_a?(Prism::BlockNode) && !branch.block.parameters
      kind = leaf(single_body(branch.block), helpers) or return
      { format: name, kind:, line: branch.location.start_line }
    end
    rows unless rows.empty? || rows.uniq { _1.fetch(:format) }.length != rows.length
  end

  def self.wrappers(files, controllers, formats, helpers)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/controllers/") }, true)
    classes = controllers.map { groups.fetch(_1.fetch(:owner)).first }
    methods = classes.flat_map { |_, node| (node.body&.body || []).grep(Prism::DefNode) }
    return [] if methods.any? { %i[head redirect_to respond_to].include?(_1.name) }
    counts = methods.map(&:name).tally
    classes.flat_map do |path, klass|
      visibility = "public"
      (klass.body&.body || []).filter_map do |node|
        if %i[private protected public].any? { call?(node, _1) } && !node.arguments
          visibility = node.name.to_s
        end
        next unless visibility != "protected" && node.is_a?(Prism::DefNode) && !node.receiver && !node.parameters && counts[node.name] == 1
        call = single_body(node)
        branches = arms(call, formats, helpers)
        next if branches && files.fetch(path).lines.fetch(call.location.end_line - 1).strip != "end"
        type = branches ? branches.map { _1.fetch(:kind) }.uniq.join(" | ") : leaf(call, nil)
        next unless type
        { owner: klass.constant_path.slice, method: node.name.to_s, path:, line: node.location.start_line,
          visibility:, type:, arms: branches, annotation_line: (call.location.end_line if branches) }
      end
    end
  end

  def self.probe(signature, report)
    return { accepted: 0, rejected: 0 } unless report[:controller]
    ruby = <<~RUBY
      class SigfactoryControllerResponseProbe < ActionController::Base
        def empty_body = head(:no_content)
        def wrong_status = head(:no_content)
        def wrapper
          respond_to do |reply|
            reply.html { head(:accepted) }
          end #: true
        end
        def wrong_wrapper = wrapper
      end
    RUBY
    rbs = <<~RBS
      class SigfactoryControllerResponseProbe < ::ActionController::Base
        def empty_body: () -> true
        def wrong_status: () -> ::Integer
        def wrapper: () -> true
        def wrong_wrapper: () -> ::Integer
      end
    RBS
    diagnostics = Portable.measure({ "app/controller_response_probe.rb" => ruby }, signature + rbs)[:diagnostics]
    expected = [3, 9].map { [_1, "Ruby::MethodBodyTypeMismatch"] }
    raise "Unexpected response diagnostics #{diagnostics}" unless diagnostics.map { _1.values_at(:line, :id) }.sort == expected
    { accepted: 2, rejected: expected.size }
  end

  def self.render(files, checked, signature, report, output, lock, cache)
    path = File.join(output, "controller_response_observations.json")
    return [signature, checked, { unresolved: "no controller response conformance" }] unless File.file?(path)
    conformance = JSON.parse(File.read(path))
    return [signature, checked, { unresolved: conformance["unresolved"] }] if conformance["unresolved"]
    expected = JSON.parse(JSON.generate(plan(lock, cache)))
    raise "Different controller response sources" unless conformance.slice("lock", "sources", "turbo") == expected
    return [signature, checked, { observations: conformance, wrappers: [] }] unless report[:contracts][:strong_parameters][:sources]
    formats = conformance.fetch("formats").keys
    helpers = report[:contracts].fetch(:routes).fetch(:helpers, []).map { _1.fetch("name") } if report[:contracts].dig(:redirects, :written)
    inferred = wrappers(files, report[:contracts][:strong_parameters].fetch(:controllers), formats, helpers)
    rbs = +<<~RBS
      module ::ActionController::MimeResponds
        class Collector
      #{formats.map { "    def #{_1}: () { () -> top } -> void" }.join("\n")}
        end
      end
      class ::ActionController::Base
        def head: (::Integer | ::Symbol | nil) -> true
        def respond_to: () { (::ActionController::MimeResponds::Collector) -> void } -> top
      end
    RBS
    inferred.group_by { _1.fetch(:owner) }.each do |name, rows|
      rbs << "class ::#{name}\n"
      rows.each do |row|
        visibility = row[:visibility] == "private" ? "private " : ""
        rbs << "  #{visibility}def #{row.fetch(:method)}: () -> (#{row.fetch(:type)})\n"
      end
      rbs << "end\n"
    end
    annotated = checked.dup
    inferred.select { _1[:annotation_line] }.group_by { _1.fetch(:path) }.each do |file, rows|
      lines = annotated.fetch(file).lines
      rows.each { |row| lines.fetch(row.fetch(:annotation_line) - 1).sub!(/(?=\r?\n|\z)/, " #: (#{row.fetch(:type)})") }
      annotated[file] = lines.join
    end
    [signature + rbs, annotated, { observations: conformance, controller: true, wrappers: inferred,
      assumptions: ["standard Rails controller and MIME dispatch", "archived MIME registrations are active",
        "no dynamic overrides of head, redirect_to or respond_to", "only normal return values"] }]
  end
end

if $PROGRAM_NAME == __FILE__
  lock, cache = ARGV
  puts JSON.pretty_generate(PortableControllerResponses.plan(File.binread(lock), cache))
end

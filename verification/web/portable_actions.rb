# frozen_string_literal: true

require_relative "../application/portable_flow"
require_relative "../dependencies/inventory"
require_relative "../dependencies/method_digests"

# Entry facts apply to framework dispatch only. Leave the original file
# untouched and preserve source coordinates in the checker copy.
module PortableActions
  # action_conformance dispatches each Lean case through the callbacks.
  OBSERVED_BY = %w[action_conformance].freeze

  def self.sources(lock, cache)
    gem = Inventory.packages(lock, cache).find { _1[:name] == "actionpack" }
    return unless gem && gem[:sha256]
    Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |path, entry|
      next unless path == "lib/abstract_controller/callbacks.rb"
      source = entry.read
      markers = ["define_callbacks :process_action,",
                 "terminator: ->(controller, result_lambda) { result_lambda.call; controller.performed? },",
                 "_normalize_callback_option(options, :only, :if)",
                 "_normalize_callback_option(options, :except, :unless)",
                 "run_callbacks(:process_action) do"]
      offsets = markers.map { MethodDigests.find(source, _1) }
      return if offsets.include?(nil)
      return unless MethodDigests.reviewed?(gem.fetch(:id), path, source, markers, offsets.map(&:succ))
      return { path:, digest: Digest::SHA256.hexdigest(source), lines: offsets.map(&:succ) }
    end
    nil
  end

  def self.policy(call)
    return unless call.name == :before_action && !call.receiver && !call.block
    args = call.arguments&.arguments
    return unless args && (1..2).cover?(args.size) && args.first.is_a?(Prism::SymbolNode)
    name = args.first.unescaped
    return [name, "all", []] if args.one?
    opts = args.last
    return unless opts.is_a?(Prism::KeywordHashNode) && opts.elements.one?
    pair = opts.elements.first
    return unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
    mode = pair.key.unescaped
    return unless %w[only except].include?(mode)
    values = pair.value.is_a?(Prism::ArrayNode) ? pair.value.elements : [pair.value]
    return unless values.all? { _1.is_a?(Prism::SymbolNode) }
    [name, mode, values.map(&:unescaped)]
  end

  def self.infer(node, models, lines)
    return unless node.body.is_a?(Prism::StatementsNode)
    calls, defs = node.body.body.partition { _1.is_a?(Prism::CallNode) }
    return unless calls.size == 2 && calls.last.slice == "private"
    return unless defs.all? { _1.is_a?(Prism::DefNode) && !_1.receiver }
    return unless defs.uniq(&:name).size == defs.size
    filter = policy(calls.first) or return
    setter, mode, names = filter
    boundary = calls.last.location.start_offset
    method = defs.find { _1.name.to_s == setter && _1.location.start_offset > boundary }
    return unless method && !method.parameters && method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
    write = method.body.body.first
    return unless write.is_a?(Prism::InstanceVariableWriteNode)
    result = PortableFlow.result(write.value, {}, {}, models) or return
    variable = write.name.to_s
    return unless variable.match?(/\A@[a-z_]\w*\z/)
    conflict = node.breadth_first_search do |n|
      (n.type.to_s.start_with?("instance_variable_") && n.name == write.name &&
        !n.equal?(write) && !n.is_a?(Prism::InstanceVariableReadNode)) ||
        (n.is_a?(Prism::CallNode) && %i[instance_variable_set remove_instance_variable].include?(n.name))
    end
    return if conflict
    entries = defs.filter_map do |action|
      next if action.location.start_offset > boundary || action.parameters
      line = action.location.start_line
      name = action.name.to_s
      next unless lines.fetch(line - 1).strip == "def #{name}"
      runs = mode == "all" || (names.include?(name) == (mode == "only"))
      type = "::#{result[:owner]}#{'?' if !runs || result[:optional]}"
      { name:, line:, runs:, type: }
    end
    { setter:, mode:, names:, variable:, finder: result, assignment: write.location.start_line,
      callback: calls.first.location.start_line, entries: }
  end

  def self.annotate(files, models, source)
    copies = files.dup
    facts = []
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/") })
    base = groups["ApplicationController"]
    if source && base.one? && base.first.last.superclass&.slice == "ActionController::Base"
      groups.each do |owner, nodes|
        next unless nodes.one?
        path, node = nodes.first
        next unless path.start_with?("app/controllers/") && node.superclass&.slice == "ApplicationController"
        lines = copies.fetch(path).lines
        fact = infer(node, models, lines) or next
        fact[:entries].each do |action|
          lines.fetch(action[:line] - 1).sub!(/(?=\r?\n|\z)/, " # @type ivar #{fact[:variable]}: #{action[:type]}")
        end
        copies[path] = lines.join
        facts << fact.merge(owner:, path:)
      end
    end
    [copies, { source:, controllers: facts, assumptions: ["fresh Rails dispatch, no direct action calls",
      "no overrides, inherited or dynamic writes or filter changes", "standard finder and callback semantics"] }]
  end

  def self.probe(files, sig, report)
    copies = files.dup
    expected = []
    report[:controllers].each do |fact|
      lines = copies.fetch(fact[:path]).lines
      fact[:entries].each do |entry|
        sentinel = "__action_probe_#{expected.size}__"
        lines.fetch(entry[:line] - 1) << "  #{fact[:variable]}.#{sentinel}\n"
        type = entry[:type]
        receiver = type.end_with?("?") ? "(#{type.chop} | nil)" : type
        expected << [fact[:path], "Type `#{receiver}` does not have method `#{sentinel}`"]
      end
      copies[fact[:path]] = lines.join
    end
    return 0 if expected.empty?
    ds = Portable.measure(copies, sig)[:diagnostics]
    actual = ds.select { _1[:id] == "Ruby::NoMethod" && _1[:message].include?("__action_probe_") }
    raise "Unexpected action types: #{expected - actual.map { |d| d.values_at(:path, :message) }}" unless
      actual.map { |d| d.values_at(:path, :message) }.sort == expected.sort
    expected.size
  end
end

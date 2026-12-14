# frozen_string_literal: true

require "psych"
require_relative "portable_flow"
require_relative "../dependencies/inventory"
require_relative "../dependencies/method_digests"

# A scoped experiment for the test adapter. Values returned by production
# transports are independent and must not inherit these signatures.
module PortableEffects
  CABLE = "::Array[top]?"
  MARKERS = {
    "turbo-rails" => {
      "app/models/concerns/turbo/broadcastable.rb" => %w[replace append].map { "Turbo::StreamsChannel.broadcast_#{_1}_to(" } + ["unless suppressed_turbo_broadcasts?"],
      "app/channels/turbo/streams/broadcasts.rb" => ["action: :replace,", "action: :append,", "Turbo::Streams::Broadcasts#broadcast_action_to: broadcast_stream_to(*streamables, content:", "ActionCable.server.broadcast "]
    },
    "actioncable" => {
      "lib/action_cable/server/broadcasting.rb" => ["broadcaster_for(broadcasting, coder: coder).broadcast(message)", "server.pubsub.broadcast broadcasting, encoded"],
      "lib/action_cable/subscription_adapter/test.rb" => ["class Test < Async", "broadcasts(channel) << payload", "super"],
      "lib/action_cable/subscription_adapter/async.rb" => ["class Async < Inline", "class AsyncSubscriberMap < SubscriberMap"],
      "lib/action_cable/subscription_adapter/inline.rb" => ["subscriber_map.broadcast(channel, payload)"],
      "lib/action_cable/subscription_adapter/subscriber_map.rb" => [
        # remove_subscriber holds the same guard since Rails 8.2.
        "ActionCable::SubscriptionAdapter::SubscriberMap#broadcast: return if !@subscribers.key?(channel)",
        "@subscribers[channel].dup", "list.each do |subscriber|"
      ]
    }
  }.freeze

  def self.sources(root, cache)
    path = File.join(root, "config/cable.yml")
    return unless File.file?(path) && File.realpath(path).start_with?(root + "/")
    config = File.binread(path)
    return if config.include?("<%")
    data = Psych.safe_load(config)
    return unless data.is_a?(Hash) && data["test"].is_a?(Hash) && data["test"]["adapter"] == "test"
    packages = Inventory.packages(File.read("#{root}/Gemfile.lock"), cache)
    evidence = { "config/cable.yml" => { digest: Digest::SHA256.hexdigest(config) } }
    MARKERS.each do |name, paths|
      gem = packages.find { _1[:name] == name } or return
      return unless gem[:sha256]
      Inventory.sources(File.join(cache, "#{gem.fetch(:id)}.gem")) do |file, entry|
        patterns = paths[file] or next
        source = entry.read
        offsets = patterns.map { MethodDigests.find(source, _1, part: true) }
        return if offsets.include?(nil)
        return unless MethodDigests.reviewed?(gem.fetch(:id), file, source, patterns, offsets.map(&:succ))
        evidence[file] = { gem: gem[:id], digest: Digest::SHA256.hexdigest(source), lines: offsets.map(&:succ) }
      end
      return unless (paths.keys - evidence.keys).empty?
    end
    evidence
  rescue Psych::Exception
    nil
  end

  def self.argument(node, fixtures, bindings)
    case node
    when Prism::InstanceVariableReadNode
      value = bindings[node.name]
      "::#{value[:owner]}" if value && !value[:optional]
    when Prism::StringNode then "::String"
    when Prism::IntegerNode then "::Integer"
    when Prism::TrueNode, Prism::FalseNode then "bool"
    when Prism::CallNode
      value = PortableFlow.result(node, fixtures, {}, {})
      "::#{value[:owner]}" if value && value[:via] == "fixture"
    end
  end

  # Resolve reads of a fixture assigned at test entry. A second write or
  # any explicit block parameter can invalidate the binding.
  def self.local_reads(klass, fixtures)
    reads = {}
    return reads unless klass.body.is_a?(Prism::StatementsNode)
    klass.body.body.each do |call|
      next unless call.is_a?(Prism::CallNode) && !call.receiver && call.name == :test
      block = call.block
      next unless block.is_a?(Prism::BlockNode) && block.body.is_a?(Prism::StatementsNode)
      write = block.body.body.first
      next unless write.is_a?(Prism::LocalVariableWriteNode)
      fact = PortableFlow.result(write.value, fixtures, {}, {})
      next unless fact && fact[:via] == "fixture"
      offsets = []
      conflict = block.breadth_first_search do |n|
        if n.is_a?(Prism::LocalVariableReadNode)
          offsets << n.location.start_offset if n.name == write.name && n.location.start_offset >= write.location.end_offset
          false
        else
          n.is_a?(Prism::BlockParametersNode) || n.is_a?(Prism::DefNode) ||
            (n.type.to_s.start_with?("local_variable_") && !n.equal?(write) && n.name == write.name)
        end
      end
      offsets.each { |offset| reads[offset] = "::#{fact[:owner]}" } unless conflict
    end
    reads
  end

  # These calls are input hypotheses. A test file is not a test run.
  def self.inputs(files, report)
    sites = Hash.new { |h, k| h[k] = [] }
    # The flow contract notes its fixtures and bindings; with no such
    # contract in the run there are none.
    flow = report.dig(:contracts, :flow) || {}
    fixtures = flow.fetch(:fixtures, {})
    report[:assertions][:classes].each do |row|
      bindings = flow.fetch(:bindings, {})[row[:name]] or next
      klass = PortableSchema.class_at(files.fetch(row[:path]), row[:line])
      reads = local_reads(klass, fixtures)
      klass.breadth_first_search do |n|
        if n.is_a?(Prism::CallNode) && n.receiver.is_a?(Prism::InstanceVariableReadNode) && !n.block
          receiver = bindings[n.receiver.name]
          if receiver && !receiver[:optional]
            args = (n.arguments&.arguments || []).map do |arg|
              if arg.is_a?(Prism::LocalVariableReadNode)
                reads[arg.location.start_offset]
              else
                argument(arg, fixtures, bindings)
              end
            end
            sites[[receiver[:owner], n.name]] << { path: row[:path], line: n.location.start_line, args: }
          end
        end
        false
      end
    end
    sites
  end

  def self.analyze(method, known, cable)
    return unless method.body.is_a?(Prism::StatementsNode)
    params = method.parameters
    return if params && !params.compact_child_nodes.all? { _1.is_a?(Prism::RequiredParameterNode) }
    exits = []
    unsafe = method.body.breadth_first_search do |n|
      if n.is_a?(Prism::ReturnNode)
        values = n.arguments&.arguments || []
        exits << (values.empty? ? :nil_node : values.first.type)
        values.size > 1
      else
        %i[def_node lambda_node rescue_node ensure_node].include?(n.type)
      end
    end
    return if unsafe
    tail = method.body.body.last
    if tail.is_a?(Prism::TrueNode) && exits.uniq == [:false_node]
      return { result: "bool", via: "literal", exits:, arity: params&.requireds&.size || 0 }
    end
    return unless exits.all? { _1 == :nil_node }
    return unless tail.is_a?(Prism::CallNode) && !tail.receiver && !tail.block && !tail.safe_navigation?
    args = tail.arguments&.arguments || []
    if cable && %i[broadcast_replace_to broadcast_append_to].include?(tail.name)
      return unless args.first.is_a?(Prism::SelfNode)
    else
      target = known[tail.name] or return
      return unless target[:result] == CABLE && target[:arity] == args.size
      return if args.any? { _1.is_a?(Prism::SplatNode) || _1.is_a?(Prism::KeywordHashNode) }
    end
    { result: CABLE, via: tail.name.to_s, exits:, arity: params&.requireds&.size || 0 }
  end

  def self.render(files, report, text, source)
    groups = PortableSchema.model_nodes(files.select { |path, _| path.start_with?("app/") }, true)
    sites = inputs(files, report)
    rows = []
    report[:models].each do |model|
      owner = model[:owner]
      next unless groups[owner].one?
      path, node = groups[owner].first
      body = node.body&.body || []
      defs = body.grep(Prism::DefNode).reject(&:receiver).group_by(&:name)
      cable = source && (defs.keys & %i[broadcast_replace_to broadcast_append_to]).empty?
      known = {}
      loop do
        size = known.size
        defs.each do |name, methods|
          next unless methods.one? && !known.key?(name) && name.match?(/\A[a-z_]\w*[?!]?\z/)
          fact = analyze(methods.first, known, cable) or next
          known[name] = fact
        end
        break if known.size == size
      end
      public_defs = body.take_while { !(_1.is_a?(Prism::CallNode) && %i[private protected].include?(_1.name)) }
      members = []
      known.each do |name, fact|
        method = defs.fetch(name).first
        witnesses = sites[[owner, name]]
        args = witnesses.map { _1[:args] }.uniq
        types = fact[:arity].zero? ? [] : args.one? && args.first
        emit = public_defs.include?(method) && types && !types.include?(nil) && types.size == fact[:arity]
        rows << fact.merge(owner:, path:, line: method.location.start_line, name: name.to_s, witnesses:, emitted: !!emit)
        members << "  def #{name}: (#{types.join(', ')}) -> #{fact[:result]}" if emit
      end
      text += "class ::#{owner}\n#{members.join("\n")}\nend\n" unless members.empty?
    end
    [text, { source:, rows:, assumptions: ["test adapter and ordinary Turbo, Action Cable and notification dispatch",
      "no overrides, nonlocal control transfers or dynamic redefinition", "test input classes are hypotheses, not exhaustive domains"] }]
  end
end

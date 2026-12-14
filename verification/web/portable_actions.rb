# frozen_string_literal: true

require_relative "../application/portable_flow"

# The shared part of the controller action contract
# (contracts/gems/actionpack/actions): the read of one controller's
# before_action and finder, and the probe that the chain runs on the
# checked files with the contract's notes. A probe of a contract puts
# its uses in a class of its own and cannot reach into the application's
# files, so this one stays a function of the chain.
#
# Boundary: this file reads source text and the measure of the chain. It
# writes no signature and no note.
module PortableActions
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

  def self.probe(files, sig, controllers)
    copies = files.dup
    expected = []
    controllers.each do |fact|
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

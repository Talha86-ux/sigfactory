# frozen_string_literal: true

# Says where the untyped calls of one checked app start: the root of each
# call's receiver chain, and, for a local variable or an instance
# variable, where that variable got its value. The count of untyped calls
# says how much is lost; this says which source to type first.
#
#   ruby verification/metrics/untyped_roots.rb <run folder> [--top 10] [--json]
#
# The run folder is the output of targets/run.sh. Its checked folder holds
# the app's files and the signatures the last stage type checked. The
# script runs scarp there once, through the scarp gem, and keeps the
# calls in <run folder>/calls.json, which a second run reads.
#
# A local is followed to the nearest write or parameter of that name before
# the read in the same def, block, class, or file, as call_gap.rb does: the
# text, not the flow. A branch that writes the local on one side only, or a
# write in a loop after the read, is read as the nearest one before it.
#
# Boundary: this file reads the checker's calls and the app's text. It
# types nothing and changes no file.
require "json"
require "open3"
require "optparse"
require "prism"

module UntypedRoots
  UNTYPED = "untyped"

  # A range as the checker gives it: start line, start column, end line,
  # end column, with columns in characters.
  def self.range(entry) = [entry.dig("start", "line"), entry.dig("start", "column"), entry.dig("end", "line"), entry.dig("end", "column")]

  def self.of_location(location) = [location.start_line, location.start_character_column, location.end_line, location.end_character_column]

  # The checker's range of a call ends before a `do` or `{` block, which
  # it reads as a node around the call.
  def self.send_range(call)
    last = call.block.is_a?(Prism::BlockNode) ? call.closing_loc || call.arguments&.location || call.message_loc || call.location : call.location
    [call.location.start_line, call.location.start_character_column, last.end_line, last.end_character_column]
  end

  # The name a reader of the counts knows a call by: the declaration the
  # checker reached, or the receiver's type and the name, or the name
  # alone when the receiver was untyped too.
  def self.call_name(entry)
    return entry["method_decls"].first if entry["method_decls"]&.any?
    return "(untyped receiver)##{entry["method_name"]}" if entry["receiver_type"] == UNTYPED
    return "(self)##{entry["method_name"]}" unless entry["receiver_type"]

    "#{entry["receiver_type"]}##{entry["method_name"]}"
  end

  # Counts by key, each with the first place it was seen, so a reader can
  # open one line of each row.
  class Tally
    def initialize = @rows = {}

    def add(key, place) = (@rows[key] ||= { "count" => 0, "example" => place })["count"] += 1

    def top(limit) = @rows.sort_by { |key, row| [-row["count"], key.to_s] }.first(limit).to_h { |key, row| [key.to_s, row] }

    def size = @rows.values.sum { _1["count"] }
  end

  def self.place(row) = "#{row[:path]}:#{row[:call].dig("start", "line")}"

  # The kind of file, by the folders Rails gives each.
  KINDS = [["controller", %r{\Aapp/controllers/}], ["model", %r{\Aapp/models/}], ["helper", %r{\Aapp/helpers/}],
           ["mailer", %r{\Aapp/mailers/}], ["job", %r{\Aapp/jobs/}], ["test", %r{\A(test|spec)/}]].freeze

  def self.kind(path) = KINDS.find { _2.match?(path) }&.first || "other"

  # One Ruby file: its tree, each node with the nodes around it, and the
  # nodes by range, so a read the checker names can be found in the text.
  class Source
    SCOPES = [Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode, Prism::ProgramNode].freeze
    WRITES = [Prism::LocalVariableWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode,
              Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableTargetNode].freeze
    PARAMETERS = [Prism::RequiredParameterNode, Prism::OptionalParameterNode, Prism::RequiredKeywordParameterNode,
                  Prism::OptionalKeywordParameterNode, Prism::RestParameterNode, Prism::KeywordRestParameterNode,
                  Prism::BlockParameterNode].freeze
    IVAR_WRITES = [Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode,
                   Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode].freeze

    attr_reader :root, :parents

    def initialize(text)
      @root = Prism.parse(text).value
      @parents = {}
      @nodes = []
      walk(@root, nil)
    end

    # The read of a local or an instance variable at a range.
    def read_at(at, kinds) = @nodes.find { |node| kinds.any? { node.is_a?(_1) } && UntypedRoots.of_location(node.location) == at }

    def ancestors(node)
      found = []
      found << node while (node = @parents[node.object_id])
      found
    end

    # Each node under a scope, in order, with the block it sits in.
    def each_under(scope, &)
      walk_scope(scope, nil, scope, &)
    end

    private

    def walk(node, parent)
      @parents[node.object_id] = parent if parent
      @nodes << node
      node.compact_child_nodes.each { walk(_1, node) }
    end

    def walk_scope(node, block, scope, &block_given)
      yield node, block
      node.compact_child_nodes.each do |child|
        next if child != scope && SCOPES.any? { child.is_a?(_1) } && !child.is_a?(Prism::ProgramNode)

        walk_scope(child, child.is_a?(Prism::BlockNode) ? child : block, scope, &block_given)
      end
    end
  end

  # Where one local got its value: [kind, detail].
  # kind is :parameter (detail: the method), :block (detail: the call
  # whose block it is a parameter of), :call (detail: the range of the
  # call), :rescue, :pattern, :multiple, :literal (detail: the node's
  # class), or :other.
  def self.local_origin(source, read)
    scope = source.ancestors(read).find { |node| Source::SCOPES.any? { node.is_a?(_1) } } || source.root
    found = nil
    source.each_under(scope) do |node, block|
      next unless node.location.start_offset < read.location.start_offset
      next unless node.respond_to?(:name) && node.name == UntypedRoots.local_name(read)
      next if block && !covers?(block, read)

      found = node if Source::WRITES.any? { node.is_a?(_1) } || Source::PARAMETERS.any? { node.is_a?(_1) }
    end
    return numbered(source, read) unless found

    lineage = source.ancestors(found)
    if Source::PARAMETERS.any? { found.is_a?(_1) } || found.is_a?(Prism::LocalVariableTargetNode) && lineage.any? { _1.is_a?(Prism::BlockParametersNode) || _1.is_a?(Prism::ParametersNode) }
      block = lineage.find { _1.is_a?(Prism::BlockNode) || _1.is_a?(Prism::LambdaNode) }
      definition = lineage.find { _1.is_a?(Prism::DefNode) }
      if block && (definition.nil? || lineage.index(block) < lineage.index(definition))
        call = source.parents[block.object_id]
        return call.is_a?(Prism::CallNode) ? [:block, send_range(call)] : [:other, "lambda"]
      end
      return [:parameter, definition&.name&.to_s || "?"]
    end
    if found.is_a?(Prism::LocalVariableTargetNode)
      return [:rescue, nil] if lineage.any? { _1.is_a?(Prism::RescueNode) && _1.reference == found }
      return [:pattern, nil] if lineage.any? { _1.is_a?(Prism::InNode) || _1.is_a?(Prism::MatchRequiredNode) || _1.is_a?(Prism::MatchPredicateNode) }
      return [:multiple, nil] if lineage.any? { _1.is_a?(Prism::MultiWriteNode) }

      return [:other, lineage.first.class.name.split("::").last]
    end
    return [:other, found.class.name.split("::").last] unless found.respond_to?(:value)

    value = found.value
    case value
    when Prism::CallNode then [:call, send_range(value)]
    when Prism::LocalVariableReadNode then local_origin(source, value)
    when Prism::ArrayNode, Prism::HashNode, Prism::StringNode, Prism::IntegerNode, Prism::SymbolNode, Prism::NilNode,
         Prism::InterpolatedStringNode, Prism::TrueNode, Prism::FalseNode, Prism::FloatNode then [:literal, value.class.name.split("::").last]
    else [:other, value.class.name.split("::").last]
    end
  end

  # `_1` and `it` have no parameter in the text: they belong to the block
  # around them.
  def self.numbered(source, read)
    return [:other, "no write found"] unless read.is_a?(Prism::ItLocalVariableReadNode) || read.name.to_s.match?(/\A_\d\z/) || read.name == :it

    block = source.ancestors(read).find { _1.is_a?(Prism::BlockNode) }
    call = block && source.parents[block.object_id]
    call.is_a?(Prism::CallNode) ? [:block, send_range(call)] : [:other, "numbered parameter"]
  end

  def self.local_name(read) = read.is_a?(Prism::ItLocalVariableReadNode) ? :it : read.name

  def self.covers?(outer, inner) = outer.location.start_offset <= inner.location.start_offset && inner.location.end_offset <= outer.location.end_offset

  # The roots of the untyped calls of one checked folder, each a Hash with
  # the call, its file, and what the root is.
  def self.roots(calls, root)
    sources = {}
    calls.fetch("files").flat_map do |file|
      path = file.fetch("path")
      entries = (file["calls"] || []).to_h { [range(_1), _1] }
      (file["calls"] || []).select { _1["kind"] == UNTYPED }.map do |call|
        chain = call["receiver_chain"] || []
        first = chain.last
        { path:, call:, node: first ? first["node"] : "(none)", root: first, entries:,
          source: -> { sources[path] ||= Source.new(File.read(File.join(root, path), encoding: "UTF-8")) } }
      end
    end
  end

  # Locals and parameters by where they got their value.
  def self.locals(rows, top)
    picked = rows.select { _1[:node] == "lvar" }
    counts = Tally.new
    parameters = Tally.new
    blocks = Hash.new { |h, k| h[k] = Tally.new }
    returned = Tally.new
    others = Tally.new
    picked.each do |row|
      source = row[:source].call
      read = source.read_at(range(row[:root]), [Prism::LocalVariableReadNode, Prism::ItLocalVariableReadNode])
      kind, detail = read ? local_origin(source, read) : [:other, "read not found"]
      counts.add(kind, place(row))
      case kind
      when :parameter then parameters.add("#{owner(source, read)}##{detail}", place(row))
      when :block
        entry = row[:entries][detail]
        blocks[entry ? entry["method_name"] : "?"].add(block_receiver(entry), place(row))
      when :call
        entry = row[:entries][detail]
        returned.add(entry ? call_name(entry) : "(call not found)", place(row))
      else others.add("#{kind} #{detail}".strip, place(row))
      end
    end
    { total: picked.size, by_kind: counts.top(20), parameters: parameters.top(top),
      blocks: blocks.sort_by { |name, tally| [-tally.size, name] }.first(top).to_h { |name, tally| [name, { "count" => tally.size, "receiver" => tally.top(4) }] },
      returned: returned.top(top + 5), others: others.top(top) }
  end

  # What the receiver of the call that yields to a block was: typed,
  # untyped, or self.
  def self.block_receiver(entry)
    return "not found" if entry.nil?
    return "self" if entry["receiver"].nil?
    return "untyped" if entry["receiver_type"] == UNTYPED

    "typed"
  end

  # The calls on self that start an untyped chain, by name.
  def self.sends(rows, top)
    tally = Tally.new
    rows.select { _1[:node] == "send" }.each do |row|
      entry = row[:entries][range(row[:root])]
      tally.add(entry ? call_name(entry) : "(call not found)", place(row))
    end
    tally.top(top)
  end

  # The class and the method a node sits in, as the text names them.
  def self.owner(source, node)
    names = source.ancestors(node).select { _1.is_a?(Prism::ClassNode) || _1.is_a?(Prism::ModuleNode) }.map { _1.constant_path.slice }
    names.reverse.join("::").then { _1.empty? ? "(top)" : _1 }
  end

  # Instance variables by the kind of file, and in a controller, by where
  # the variable was written.
  def self.ivars(rows, top, root)
    picked = rows.select { _1[:node] == "ivar" }
    kinds = Tally.new
    picked.each { kinds.add(kind(_1[:path]), place(_1)) }
    writes = controller_writes(root)
    where = Tally.new
    types = Hash.new { |h, k| h[k] = Tally.new }
    names = Tally.new
    picked.select { kind(_1[:path]) == "controller" }.each do |row|
      source = row[:source].call
      read = source.read_at(range(row[:root]), [Prism::InstanceVariableReadNode])
      names.add(read&.name.to_s, place(row))
      origin, write = read ? ivar_origin(source, read, row[:path], writes) : [:not_found, nil]
      where.add(origin, place(row))
      types[origin].add(write ? value_type(write) : "(none)", place(row))
    end
    { total: picked.size, by_kind: kinds.top(10), controllers: where.size, where: where.top(10),
      types: types.to_h { |origin, tally| [origin, tally.top(top)] }, names: names.top(top) }
  end

  # Every write of an instance variable in the controllers and their
  # concerns: [path, class name, def name, node], by variable name.
  def self.controller_writes(root)
    Dir.glob("app/controllers/**/*.rb", base: root).each_with_object(Hash.new { |h, k| h[k] = [] }) do |path, found|
      source = Source.new(File.read(File.join(root, path), encoding: "UTF-8"))
      collect(source.root, source, path, found)
    end
  end

  def self.collect(node, source, path, found)
    if Source::IVAR_WRITES.any? { node.is_a?(_1) }
      definition = source.ancestors(node).find { _1.is_a?(Prism::DefNode) }
      found[node.name] << [path, owner(source, node), definition&.name, node, source]
    end
    node.compact_child_nodes.each { collect(_1, source, path, found) }
  end

  # Where a controller's read of an instance variable was written: in the
  # same def before the read, in a before_action method of the same
  # class, in another def of the same class, in another controller file
  # (a parent class or a concern), or nowhere the text shows.
  def self.ivar_origin(source, read, path, writes)
    definition = source.ancestors(read).find { _1.is_a?(Prism::DefNode) }
    klass = owner(source, read)
    all = writes[read.name]
    same = all.find { |p, o, d, node, _| p == path && o == klass && d == definition&.name && node.location.start_offset < read.location.start_offset }
    return [:same_action, same] if same

    filters = before_actions(source, read)
    filtered = all.find { |p, o, d, _, _| p == path && o == klass && d && filters.include?(d.to_s) }
    return [:before_action, filtered] if filtered

    other_def = all.find { |p, o, _, _, _| p == path && o == klass }
    return [:other_method_same_class, other_def] if other_def

    elsewhere = all.first
    return [:parent_or_concern, elsewhere] if elsewhere

    [:nowhere, nil]
  end

  # The names a class body passes to before_action, prepend_before_action,
  # or before_filter, as symbols.
  def self.before_actions(source, read)
    klass = source.ancestors(read).find { _1.is_a?(Prism::ClassNode) }
    return [] unless klass&.body

    klass.body.body.filter_map do |node|
      next unless node.is_a?(Prism::CallNode) && %i[before_action prepend_before_action append_before_action].include?(node.name)

      node.arguments&.arguments&.grep(Prism::SymbolNode)&.map(&:unescaped)
    end.flatten
  end

  # What the checker knew of the value written: a model, a relation, a
  # literal, or untyped. The type comes from the calls of the write's file.
  def self.value_type(write)
    node = write[3]
    return "(target)" unless node.respond_to?(:value)

    value = node.value
    return value.class.name.split("::").last.delete_suffix("Node") unless value.is_a?(Prism::CallNode)

    type = (@returns ||= {}).dig(write[0], send_range(value))
    type.nil? ? "(call not found)" : type
  end

  # The return types of every call of the document, by file and range. An
  # untyped one carries the start of its own chain, which is where the
  # value lost its type.
  def self.index_returns(calls)
    @returns = calls.fetch("files").to_h do |file|
      entries = (file["calls"] || []).to_h { [range(_1), _1] }
      [file.fetch("path"), entries.transform_values { |entry| returned(entry, entries) }]
    end
  end

  def self.returned(entry, entries)
    type = shape(entry["return_type"])
    return type unless type == UNTYPED
    return "untyped, declared so: #{call_name(entry)}" unless entry["kind"] == UNTYPED

    # The first call of the chain that the checker could not type.
    chain = (entry["receiver_chain"] || []).reverse
    lost = (chain.filter_map { entries[range(_1)] } + [entry]).find { _1["kind"] == UNTYPED || _1["return_type"] == UNTYPED }
    return "untyped from #{call_name(lost)}" if lost

    "untyped from #{chain.first ? chain.first["node"] : "the call"}"
  end

  # A return type as a reader of the counts groups it: untyped, a model's
  # relation or rows, or a type.
  def self.shape(type)
    return UNTYPED if type.nil? || type == UNTYPED
    return "a relation or rows (_Query, _Rows, Relation)" if type.match?(/::_(Query|Rows|Left)\b|Relation\b|CollectionProxy\b/)

    "a type (#{type.delete("()").split(/[\[|]/).first.strip.delete_suffix("?")})"
  end

  def self.calls_of(run)
    saved = File.join(run, "calls.json")
    return JSON.parse(File.read(saved)) if File.exist?(saved)

    checked = File.join(run, "checked")
    require "scarp"
    _, status = Open3.capture2e(Scarp.command_env, Scarp.executable, "check", "--format=json", "--calls", "--output=#{saved}", chdir: checked)
    abort "scarp check failed in #{checked}" unless File.exist?(saved) && [0, 1].include?(status.exitstatus)
    JSON.parse(File.read(saved))
  end

  # What the script prints, as a Hash.
  def self.report(run, top)
    calls = calls_of(run)
    index_returns(calls)
    checked = File.join(run, "checked")
    rows = roots(calls, checked)
    { untyped: rows.size, roots: rows.map { _1[:node] }.tally.sort_by { -_2 }.to_h,
      sends: sends(rows, top), locals: locals(rows, top), ivars: ivars(rows, top, checked) }
  end

  def self.main(argv)
    top = 10
    json = false
    OptionParser.new do |options|
      options.on("--top N", Integer) { top = _1 }
      options.on("--json") { json = true }
    end.parse!(argv)
    result = report(argv.fetch(0), top)
    puts json ? JSON.pretty_generate(result) : result.map { |key, value| "#{key}: #{JSON.pretty_generate(value)}" }
  end
end

UntypedRoots.main(ARGV) if $PROGRAM_NAME == __FILE__

# frozen_string_literal: true

# Compares, call by call, what two sets of signatures give the same Ruby
# files: which calls each can check, and where the other loses the type.
# The counts of `scarp stats` say how many calls each set types; they do not
# say which ones, so they cannot say what the weaker set lacks.
# It reads two documents that `scarp check --format=json --calls` wrote, one
# in each folder, and runs no checker itself: each folder has a bundle of
# its own, and a checker started from here would read this one's.
#
#   ruby verification/metrics/call_gap.rb LEFT.json RIGHT.json \
#     [--names collection,generated] [--under app,lib] [--source ROOT] [--top 50] [--json]
#
# --source names a folder with the checked files. With it, a constant that
# one side does not know is printed by its text, and a local with no type
# is followed back to the call whose result it holds.
require "json"
require "optparse"
require "prism"

module CallGap
  UNTYPED = "untyped"
  CALL_NODES = %w[send csend].freeze
  ORIGIN_NAMES = { "lvar" => "(local variable)", "ivar" => "(instance variable)", "const" => "(constant)", "self" => "(self)",
                   "block" => "(block)", "yield" => "(yield)" }.freeze

  # One side of the comparison: its name and the files of its document.
  Side = Struct.new(:name, :files)

  def self.read(path) = JSON.parse(File.read(path, encoding: "UTF-8")).fetch("files").to_h { [_1.fetch("path"), _1] }

  def self.range(entry) = [entry.dig("start", "line"), entry.dig("start", "column"), entry.dig("end", "line"), entry.dig("end", "column")]

  # A call is the same call on both sides when it is the same send of the
  # same text. A writer the checker builds around a read (`x.y += 1`) sits
  # at the read's range, so the name and the flag tell them apart.
  def self.key(entry) = [range(entry), entry["method_name"], entry["built"] ? true : false]

  def self.typed?(entry) = entry["kind"] == "typed"

  def self.result?(entry) = typed?(entry) && entry["return_type"] != UNTYPED

  def self.declaration(entry) = entry["method_decls"]&.first || "#{entry["receiver_type"]}##{entry["method_name"]}"

  # One file as both sides checked it: each side's sends by range, and the
  # file's text when the caller gave the folder.
  Place = Struct.new(:known, :lost, :text) do
    def locals = text && (@locals ||= Locals.new(text))
  end

  # Where the losing side's receiver became untyped: the call furthest back
  # whose result it does not know, named by the declaration the other side
  # reached there. The receiver's chain ends at a local; with the file's
  # text the local is followed to the call it was assigned from, or to the
  # call whose block it is a parameter of.
  def self.origin(lost, place, depth = 0)
    first = (lost["receiver_chain"] || []).reverse.find { _1["type"] == UNTYPED }
    return "(self)" unless first

    at = range(first)
    if CALL_NODES.include?(first["node"]) then origin_of_call(at, place, depth)
    elsif first["node"] == "const" && place.text then "(constant #{Locals.slice(place.text, at)})"
    elsif first["node"] == "lvar" && place.locals
      kind, from = place.locals.source(at)
      case kind
      when :call then origin_of_call(from, place, depth)
      when :block then "#{origin_of_call(from, place, depth)} (block parameter)"
      when :parameter then "(parameter)"
      else "(local variable)"
      end
    else
      ORIGIN_NAMES.fetch(first["node"], "(#{first["node"]})")
    end
  end

  # The call at a range lost the type itself when the losing side knew its
  # receiver; when it did not, the loss is further back.
  def self.origin_of_call(at, place, depth)
    lost = place.lost[at]
    return origin(lost, place, depth + 1) if lost && lost["kind"] == UNTYPED && depth < 20

    known = place.known[at]
    known ? declaration(known) : "(call)"
  end

  # The locals of one file: for a read, the last thing before it in the same
  # method that gave the local a value. It reads the text alone, so a local
  # assigned on two branches is followed to the later one.
  class Locals
    SCOPES = [Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode].freeze
    WRITES = [Prism::LocalVariableWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode].freeze
    PARAMETERS = [Prism::RequiredParameterNode, Prism::OptionalParameterNode, Prism::RequiredKeywordParameterNode,
                  Prism::OptionalKeywordParameterNode, Prism::RestParameterNode, Prism::KeywordRestParameterNode].freeze

    def self.slice(text, at)
      lines = text.lines
      at[0] == at[2] ? lines[at[0] - 1].to_s[at[1]...at[3]].to_s : lines[at[0] - 1].to_s[at[1]..].to_s.strip
    end

    def initialize(text)
      @root = Prism.parse(text).value
    end

    # [:call, range], [:block, range of the call the block is given to],
    # [:parameter], or nil when the text does not settle it.
    def source(at)
      path = path_to(@root, at) or return
      read = path.last
      scope = path.reverse.find { |node| SCOPES.any? { node.is_a?(_1) } } || @root
      found = nil
      visit(scope, scope) do |node, block|
        next unless node.location.start_offset < read.location.start_offset

        if WRITES.any? { node.is_a?(_1) } && node.name == read.name
          found = [node, nil]
        elsif PARAMETERS.any? { node.is_a?(_1) } && node.name == read.name && (block.nil? || covers?(block, read))
          found = [node, block]
        end
      end
      node, block = found
      if node.nil? then nil
      elsif block then [:block, send_range(block)]
      elsif !node.respond_to?(:value) then [:parameter]
      elsif node.value.is_a?(Prism::CallNode) then [:call, send_range(node.value)]
      elsif node.value.is_a?(Prism::LocalVariableReadNode) then source(range_of(node.value.location))
      end
    end

    private

    def range_of(location) = [location.start_line, location.start_character_column, location.end_line, location.end_character_column]

    def covers?(outer, inner) = outer.location.start_offset <= inner.location.start_offset && inner.location.end_offset <= outer.location.end_offset

    # The checker's range of a call ends before a `do` or `{` block, which
    # it reads as a node around the call.
    def send_range(call)
      last = if call.block.is_a?(Prism::BlockNode) then call.closing_loc || call.arguments&.location || call.message_loc || call.location
             else call.location
             end
      [call.location.start_line, call.location.start_character_column, last.end_line, last.end_character_column]
    end

    def path_to(node, at, path = [])
      return unless node

      path += [node]
      return path if node.is_a?(Prism::LocalVariableReadNode) && range_of(node.location) == at

      node.compact_child_nodes.each do |child|
        found = path_to(child, at, path)
        return found if found
      end
      nil
    end

    # Every node of a scope with the call whose block's parameter it is, if
    # it is one. Another method or class body is another scope.
    def visit(node, scope, owner = nil, &block)
      node.compact_child_nodes.each do |child|
        next if SCOPES.any? { child.is_a?(_1) } && !child.equal?(scope)

        if child.is_a?(Prism::CallNode) && child.block.is_a?(Prism::BlockNode)
          (child.compact_child_nodes - [child.block]).each { |part| yield part, owner; visit(part, scope, owner, &block) }
          child.block.parameters&.then { |parameters| visit(parameters, scope, child, &block) }
          child.block.body&.then { |body| yield body, owner; visit(body, scope, owner, &block) }
        else
          yield child, owner
          visit(child, scope, owner, &block)
        end
      end
    end
  end

  def self.tally(rows, top) = rows.tally.sort_by { |name, count| [-count, name] }.first(top).map { |name, count| { name: name, calls: count } }

  # What `winner` gives and `loser` does not, on the calls both documents
  # have: the calls only the winner can check, by the declaration each
  # reaches and by where the loser lost the receiver's type, and the calls
  # both can check whose result only the winner knows.
  def self.advantage(pairs, top)
    lost = pairs.select { |win, lose, _| typed?(win) && lose["kind"] == UNTYPED }
    frontier = pairs.select { |win, lose, _| result?(win) && typed?(lose) && !result?(lose) }
    { calls: lost.size,
      by_declaration: tally(lost.map { |win, _, _| declaration(win) }, top),
      by_origin: tally(lost.map { |_, lose, place| origin(lose, place) }, top),
      results: frontier.size,
      results_by_declaration: tally(frontier.map { |win, _, _| declaration(win) }, top) }
  end

  def self.counts(calls, errors)
    { calls: calls.size, typed: calls.count { typed?(_1) }, untyped: calls.count { _1["kind"] == UNTYPED },
      with_result: calls.count { result?(_1) }, errors: errors.size }
  end

  def self.errors(file) = (file["diagnostics"] || []).select { _1["severity"] == "error" }

  def self.error_key(path, diagnostic) = [path, diagnostic.dig("start", "line"), diagnostic.dig("start", "column"), diagnostic["code"]]

  def self.compare(left, right, under: %w[app lib], top: 50, source: nil)
    wanted = ->(path, file) { file["kind"] == "ruby" && under.any? { path.start_with?("#{_1}/") } }
    read = ->(side) { side.files.select { |path, file| wanted.(path, file) && file["status"] == "typed" }.keys }
    files = (read.(left) & read.(right)).sort
    unread = [left, right].to_h do |side|
      other = side.equal?(left) ? right : left
      [side.name, (read.(other) - read.(side)).sort]
    end
    pairs = { left.name => [], right.name => [] }
    alone = { left.name => 0, right.name => 0 }
    totals = { left.name => [[], []], right.name => [[], []] }
    only_errors = { left.name => [], right.name => [] }
    files.each do |path|
      calls = [left, right].map { |side| (side.files.fetch(path)["calls"] || []).group_by { key(_1) }.transform_values(&:first) }
      by_range = [left, right].map { |side| (side.files.fetch(path)["calls"] || []).reject { _1["built"] }.to_h { [range(_1), _1] } }
      found = [left, right].map { |side| errors(side.files.fetch(path)) }
      text = source && File.read(File.join(source, path), encoding: "UTF-8")
      [left, right].each_with_index do |side, index|
        totals[side.name][0].concat(calls[index].values)
        totals[side.name][1].concat(found[index])
        alone[side.name] += (calls[index].keys - calls[1 - index].keys).size
        theirs = found[1 - index].to_set { error_key(path, _1) }
        only_errors[side.name].concat(found[index].reject { theirs.include?(error_key(path, _1)) }
          .map { { path: path, line: _1.dig("start", "line"), column: _1.dig("start", "column"), code: _1["code"], message: _1["message"] } })
        (calls[index].keys & calls[1 - index].keys).each do |shared|
          pairs[side.name] << [calls[index].fetch(shared), calls[1 - index].fetch(shared), Place.new(by_range[index], by_range[1 - index], text)]
        end
      end
    end
    { under: under, files: files.size, unread: unread,
      sides: [left, right].to_h { |side| [side.name, counts(*totals[side.name]).merge(calls_alone: alone[side.name])] },
      only: [left, right].to_h do |side|
        [side.name, advantage(pairs[side.name], top).merge(errors: only_errors[side.name].size,
                                                                 errors_by_code: tally(only_errors[side.name].map { _1[:code] }, top),
                                                                 error_list: only_errors[side.name])]
      end }
  end

  def self.share(part, whole) = whole.zero? ? "-" : format("%.1f%%", 100.0 * part / whole)

  def self.report(result)
    lines = ["#{result[:files]} files under #{result[:under].join(", ")} that both sides read"]
    result[:unread].each { |name, paths| lines << "#{name} did not read #{paths.size}: #{paths.join(" ")}" unless paths.empty? }
    result[:sides].each do |name, count|
      lines << "#{name}: #{count[:calls]} calls, #{count[:typed]} typed (#{share(count[:typed], count[:calls])}), " \
               "#{count[:with_result]} with a known result (#{share(count[:with_result], count[:calls])}), " \
               "#{count[:untyped]} untyped, #{count[:errors]} errors, #{count[:calls_alone]} calls the other side does not list"
    end
    result[:only].each do |name, only|
      lines << "" << "only #{name} checks #{only[:calls]} calls. By the declaration reached:"
      only[:by_declaration].each { lines << format("  %5d  %s", _1[:calls], _1[:name]) }
      lines << "where the other side lost the receiver's type:"
      only[:by_origin].each { lines << format("  %5d  %s", _1[:calls], _1[:name]) }
      lines << "both check #{only[:results]} calls whose result only #{name} knows. By declaration:"
      only[:results_by_declaration].each { lines << format("  %5d  %s", _1[:calls], _1[:name]) }
      lines << "#{only[:errors]} errors only #{name} reports: #{only[:errors_by_code].map { "#{_1[:name]} #{_1[:calls]}" }.join(", ")}"
    end
    lines.join("\n")
  end
end

if $PROGRAM_NAME == __FILE__
  options = { names: %w[left right], under: %w[app lib], top: 50 }
  parser = OptionParser.new do |opts|
    opts.on("--names A,B", Array) { options[:names] = _1 }
    opts.on("--under A,B", Array) { options[:under] = _1 }
    opts.on("--source ROOT") { options[:source] = _1 }
    opts.on("--top N", Integer) { options[:top] = _1 }
    opts.on("--json") { options[:json] = true }
  end
  left, right = parser.parse(ARGV)
  abort "usage: call_gap.rb LEFT.json RIGHT.json [--names A,B] [--under app,lib] [--source ROOT] [--top N] [--json]" unless right && options[:names].size == 2
  result = CallGap.compare(CallGap::Side.new(options[:names][0], CallGap.read(left)), CallGap::Side.new(options[:names][1], CallGap.read(right)),
                           under: options[:under], top: options[:top], source: options[:source])
  puts options[:json] ? JSON.pretty_generate(result) : CallGap.report(result)
end

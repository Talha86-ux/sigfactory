# frozen_string_literal: true

require_relative "../models/portable_schema"
require_relative "portable_objects"
require_relative "portable_tally"

module PortableNumeric
  def self.simple_call(node, name)
    node.is_a?(Prism::CallNode) && node.name == name && !node.safe_navigation? && !node.arguments && !node.block
  end

  # Source of the input type is an already typed array parameter and
  # one lexical map block passing its element directly to the parser.
  def self.map_sites(helper)
    input = PortableObjects.parameter(helper)
    return [] unless input && helper.body.is_a?(Prism::StatementsNode)
    reassigned = helper.body.breadth_first_search do |node|
      node.type.to_s.match?(/\Alocal_variable_.*(?:write|target)_node\z/) && node.name == input
    end
    return [] if reassigned
    helper.body.body.filter_map do |node|
      next unless node.is_a?(Prism::LocalVariableWriteNode)
      compact = node.value
      next unless simple_call(compact, :compact)
      map = compact.receiver
      next unless PortableTally.call?(map, input, :map) && !map.arguments && map.block.is_a?(Prism::BlockNode)
      params = map.block.parameters
      next unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?
      param = params.parameters
      next unless param&.requireds&.one? && param.compact_child_nodes.one? &&
                  param.requireds.first.is_a?(Prism::RequiredParameterNode)
      block = map.block.body
      next unless block.is_a?(Prism::StatementsNode) && block.body.one?
      dependent = block.body.first
      next unless dependent.is_a?(Prism::CallNode) && !dependent.receiver && !dependent.block && !dependent.safe_navigation?
      args = dependent.arguments&.arguments
      arg = args.first if args&.one?
      next unless arg.is_a?(Prism::LocalVariableReadNode) && arg.depth.zero? && arg.name == param.requireds.first.name
      { parser: dependent.name, line: node.location.start_line, column: node.location.start_column, collection: node.name }
    end
  end

  def self.literal_argument(call, input, name, shape)
    return false unless PortableTally.call?(call, input, name) && !call.block && call.arguments&.arguments&.one?
    call.arguments.arguments.first.is_a?(shape)
  end

  def self.parser(method)
    input = PortableObjects.parameter(method)
    return unless input && method.body.is_a?(Prism::StatementsNode)
    *guards, tail = method.body.body
    exits = guards.map do |guard|
      return unless PortableTally.returns?(guard) &&
                    literal_argument(guard.predicate, input, :==, Prism::StringNode)
      arg = guard.statements.body.first.arguments&.arguments
      return unless arg&.one? && arg.first.is_a?(Prism::FloatNode)
      { line: guard.location.start_line, result: "::Float" }
    end
    return unless tail.is_a?(Prism::IfNode) &&
                  literal_argument(tail.predicate, input, :match?, Prism::RegularExpressionNode)
    yes = tail.statements
    no = tail.subsequent
    return unless yes&.body&.one? && no.is_a?(Prism::ElseNode) && no.statements&.body&.one?
    converted = yes.body.first
    return unless PortableTally.call?(converted, input, :to_f) && !converted.arguments && !converted.block &&
                  no.statements.body.first.is_a?(Prism::NilNode)
    exits + [{ line: converted.location.start_line, result: "::Float" },
             { line: no.statements.body.first.location.start_line, result: "nil" }]
  end

  def self.nonempty_guard?(node, collection)
    return false unless node.is_a?(Prism::IfNode) && node.statements.is_a?(Prism::StatementsNode)
    condition = node.predicate
    return false unless condition.is_a?(Prism::CallNode) && condition.name == :> &&
                        !condition.block && !condition.safe_navigation? &&
                        PortableTally.call?(condition.receiver, collection, :size) &&
                        !condition.receiver.block && !condition.receiver.arguments
    args = condition.arguments&.arguments
    args&.one? && args.first.is_a?(Prism::IntegerNode) && args.first.value >= 0
  end

  def self.mean?(node, collection)
    return false unless node.is_a?(Prism::CallNode) && node.name == :/ && !node.block && !node.safe_navigation?
    args = node.arguments&.arguments
    args&.one? && simple_call(node.receiver, :sum) && simple_call(args.first, :size) &&
      PortableTally.call?(node.receiver, collection, :sum) && PortableTally.call?(args.first, collection, :size)
  end

  def self.annotation_sites(helper, use)
    statements = helper.body.body
    index = statements.index do |node|
      node.location.start_line == use[:line] && node.location.start_column == use[:column]
    end
    return [] unless index
    collection = use[:collection]
    annotations = [[statements.fetch(index), "::Array[::Float]", "compact"]]
    branch = statements[index + 1]
    return annotations unless nonempty_guard?(branch, collection)
    branch.statements.body.each do |assignment|
      break unless assignment.is_a?(Prism::LocalVariableWriteNode) && assignment.name != collection
      call = assignment.value
      if %i[min max].any? { simple_call(call, _1) && PortableTally.call?(call, collection, _1) }
        annotations << [assignment, "::Float", call.name.to_s]
      elsif mean?(call, collection)
        annotations << [assignment, "::Float", "mean"]
      else
        break
      end
    end
    annotations
  end

  def self.annotate(files, objects, report)
    copies = files.dup
    rows = []
    objects.each do |object|
      path = object[:path]
      parsers = report.fetch(:parsers).select { _1[:owner] == object[:owner] }
      next if parsers.empty?
      klass = PortableSchema.parse(copies.fetch(path)).grep(Prism::ClassNode).find { _1.constant_path.slice == object[:owner] }
      helper = klass.body.body.grep(Prism::DefNode).find { _1.name.to_s == object[:helper] }
      lines = copies.fetch(path).lines
      parsers.flat_map { _1[:uses] }.each do |use|
        annotation_sites(helper, use).each do |statement, type, via|
          line = lines.fetch(statement.location.end_line - 1)
          next unless line.byteslice(statement.location.end_column..).strip.empty?
          line.sub!(/(?=\r?\n|\z)/, " #: #{type}")
          rows << { path:, line: statement.location.end_line, type:, via: }
        end
      end
      copies[path] = lines.join
    end
    [copies, rows]
  end

  def self.render(files, objects, signature)
    rows = []
    objects.each do |object|
      next unless object[:input] == "::Array[::String]"
      klass = PortableSchema.parse(files.fetch(object[:path])).grep(Prism::ClassNode).find { _1.constant_path.slice == object[:owner] }
      definitions = klass.body.body.grep(Prism::DefNode).to_h { [_1.name, _1] }
      sites = map_sites(definitions.fetch(object[:helper].to_sym))
      after_private = false
      klass.body.body.each do |node|
        after_private ||= node.is_a?(Prism::CallNode) && node.slice == "private"
        next unless after_private && node.is_a?(Prism::DefNode)
        uses = sites.select { _1[:parser] == node.name }
        next if uses.empty? || !node.name.match?(/\A[a-z_]\w*[!?]?\z/)
        exits = parser(node) or next
        rows << { owner: object[:owner], path: object[:path], method: node.name, line: node.location.start_line,
                  uses:, exits:, input: "::String", type: "::Float?" }
        signature += "class ::#{object[:owner]}\n  private\n  def #{node.name}: (::String) -> ::Float?\nend\n"
      end
    end
    [signature, { parsers: rows, assumptions: ["ordinary String comparison, match? and to_f",
      "the constructor input hypothesis applies to the private helper"] }]
  end
end

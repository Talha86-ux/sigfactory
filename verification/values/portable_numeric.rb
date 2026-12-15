# frozen_string_literal: true

require_relative "../models/portable_schema"
require_relative "../contracts/shapes/objects/portable_objects"
require_relative "../contracts/shapes/tally/portable_tally"

# The shared part of the numeric contracts (contracts/shapes/numeric_parsers
# and contracts/shapes/parsed_collections) and of the formatting contract: where a
# helper maps a collection through a parser and compacts it, and the
# extrema and the mean of that collection under a nonempty guard.
#
# Boundary: this file reads Ruby text. It writes no signature and no note.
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
end

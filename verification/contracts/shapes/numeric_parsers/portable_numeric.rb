# frozen_string_literal: true

require_relative "../../../models/portable_schema"
require_relative "../objects/portable_objects"
require_relative "portable_tally"

# Where a helper maps a collection through a parser and compacts it, for
# the numeric parsers contract.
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
end

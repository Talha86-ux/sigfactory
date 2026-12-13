# frozen_string_literal: true

# Direct association filters and one-key lookups only. The inferred
# result is conditional on normal return and ordinary Rails dispatch.
require_relative "../models/portable_schema"

module PortableReturns
  def self.direct(node)
    node.is_a?(Prism::CallNode) && !node.receiver && !node.arguments && !node.block
  end

  def self.plain_name(method)
    method.name.to_s if method.name.match?(/\A[a-z_]\w*[?!]?\z/) && !method.receiver && !method.parameters
  end

  def self.extract(method, model, models)
    name = plain_name(method) or return
    return unless method.body.is_a?(Prism::StatementsNode) && method.body.body.one?
    expr = method.body.body.first
    return unless expr.is_a?(Prism::CallNode) && direct(expr.receiver) && !expr.safe_navigation?
    return if expr.breadth_first_search { |node| %i[return_node break_node].include?(node.type) }
    edge = model[:associations].find { _1[:name] == expr.receiver.name.to_s && PortableSchema.direct_collection?(_1) }
    return unless edge
    target = models.fetch(edge[:target])
    case expr.name
    when :find_by, :find_by!
      return if expr.block || !expr.arguments&.arguments&.one?
      args = expr.arguments.arguments.first
      return unless args.is_a?(Prism::KeywordHashNode) && args.elements.one?
      kv = args.elements.first
      return unless kv.is_a?(Prism::AssocNode) && kv.key.is_a?(Prism::SymbolNode) && direct(kv.value)
      field = target[:columns].find { _1[:name] == kv.key.unescaped && _1[:type] }
      arg = model[:columns].find { _1[:name] == kv.value.name.to_s && _1[:type] }
      return unless field && arg && field[:type] == arg[:type]
      type = "::#{edge[:target]}#{'?' if expr.name == :find_by}"
    when :select, :reject
      return if expr.arguments
      return unless expr.block.is_a?(Prism::BlockNode) ||
                    (expr.block.is_a?(Prism::BlockArgumentNode) && expr.block.expression.is_a?(Prism::SymbolNode))
      type = "::Array[::#{edge[:target]}]"
    else
      return
    end
    { name:, line: method.location.start_line, operation: expr.name.to_s, association: edge[:name], target: edge[:target], type: }
  end

  def self.scan(node, model, models)
    defs = (node.body&.body || []).grep(Prism::DefNode)
    groups = defs.reject(&:receiver).group_by(&:name)
    rows = []
    (node.body&.body || []).each do |stmt|
      break if stmt.is_a?(Prism::CallNode) && %i[private protected].include?(stmt.name)
      next unless stmt.is_a?(Prism::DefNode) && groups.fetch(stmt.name, []).one?
      row = extract(stmt, model, models)
      rows << row if row
    end
    rows
  end
end

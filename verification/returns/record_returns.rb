# frozen_string_literal: true

require_relative "tuple_returns"

module RecordReturns
  def self.infer(node, formals)
    if node.is_a?(Prism::ReturnNode)
      values = node.arguments&.arguments
      return unless values&.one?
      node = values.first
    end
    return unless (node.is_a?(Prism::HashNode) || node.is_a?(Prism::KeywordHashNode)) && node.elements.any?

    fields = {}
    node.elements.each do |entry|
      return unless entry.is_a?(Prism::AssocNode) && entry.key.is_a?(Prism::SymbolNode)
      name = entry.key.unescaped
      return unless name.match?(/\A[a-zA-Z_]\w*\z/) && !fields.key?(name)
      value = entry.value
      value = value.value if value.is_a?(Prism::ImplicitNode)
      item = TupleReturns.item(value, formals) or return
      fields[name] = item
    end
    fields.sort.to_h
  end

  def self.type(fields)
    entries = fields.map { |name, item| "#{name}: #{TupleReturns.element_type(item)}" }
    "{ #{entries.join(', ')} }"
  end

  def self.function(fields, arity)
    TupleReturns.function_with_return(fields.values, arity, type(fields))
  end
end

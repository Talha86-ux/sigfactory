# frozen_string_literal: true

require_relative "branch_returns"

module TupleReturns
  def self.infer(node, formals)
    if node.is_a?(Prism::ReturnNode)
      values = node.arguments&.arguments || []
      return infer(values.first, formals) if values.one?
    elsif node.is_a?(Prism::ArrayNode)
      values = node.elements
    end
    return unless values && !values.empty?

    items = values.map { item(_1, formals) }
    items if items.none?(&:nil?)
  end

  def self.item(node, formals)
    if node.is_a?(Prism::LocalVariableReadNode) && node.depth.zero?
      slot = formals.index(node.name.to_s)
      { slot:, line: node.location.start_line } if slot
    elsif (type = BranchReturns::TYPES[node.class])
      { type:, line: node.location.start_line }
    end
  end

  def self.element_type(item)
    item[:slot] ? "A#{item[:slot]}" : item.fetch(:type)
  end

  def self.type(items)
    "[#{items.map { element_type(_1) }.join(', ')}]"
  end

  def self.function(items, arity)
    function_with_return(items, arity, type(items))
  end

  def self.function_with_return(items, arity, result)
    slots = items.filter_map { _1[:slot] }.uniq.sort
    raise "Invalid tuple slot" unless slots.all? { (0...arity).cover?(_1) }
    prefix = slots.empty? ? "" : "[#{slots.map { "A#{_1}" }.join(', ')}] "
    params = (0...arity).map { |i| slots.include?(i) ? "A#{i}" : "top" }
    "#{prefix}(#{params.join(', ')}) -> #{result}"
  end
end

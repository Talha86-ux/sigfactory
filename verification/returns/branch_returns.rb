# frozen_string_literal: true

require "prism"

module BranchReturns
  TYPES = {
    Prism::StringNode => "::String", Prism::IntegerNode => "::Integer",
    Prism::FloatNode => "::Float", Prism::SymbolNode => "::Symbol",
    Prism::TrueNode => "true", Prism::FalseNode => "false", Prism::NilNode => "nil"
  }.freeze

  def self.guard(node, formals)
    case node
    when Prism::LocalVariableReadNode
      name = node.name.to_s
      { argument: formals.index(name), guard_line: node.location.start_line } if node.depth.zero? && formals.include?(name)
    when Prism::InstanceVariableReadNode
      { variable: node.name.to_s, guard_line: node.location.start_line }
    end
  end

  def self.leaf(node, types)
    line = node&.location&.start_line
    if node.is_a?(Prism::ReturnNode)
      args = node.arguments&.arguments || []
      return unless args.size <= 1
      node = args.first
    end
    type = node.nil? ? "nil" : types[node.class]
    { result: type, line: } if type
  end

  def self.expression(node, formals)
    case node
    when Prism::IfNode, Prism::UnlessNode
      condition = guard(node.predicate, formals) or return
      first = statements(node.statements, formals)
      alternate = node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause
      second = case alternate
               when Prism::ElseNode then statements(alternate.statements, formals)
               when Prism::IfNode then expression(alternate, formals)
               when nil then leaf(nil, TYPES)
               end
      return unless first && second
      first, second = second, first if node.is_a?(Prism::UnlessNode)
      condition.merge(yes: first, no: second)
    else
      leaf(node, TYPES)
    end
  end

  def self.statements(body, formals)
    return leaf(nil, TYPES) unless body
    return unless body.is_a?(Prism::StatementsNode) && !body.body.empty?
    *early, last = body.body
    tree = expression(last, formals) or return
    early.reverse_each do |step|
      return unless step.is_a?(Prism::IfNode) && !step.subsequent && step.statements&.body&.one?
      returned = step.statements.body.first
      return unless returned.is_a?(Prism::ReturnNode)
      condition = guard(step.predicate, formals) or return
      result = leaf(returned, TYPES) or return
      tree = condition.merge(yes: result, no: tree)
    end
    tree
  end

  def self.find(node, formals)
    tree = statements(node.body, formals)
    tree if tree && tree.key?(:yes)
  end

  def self.types(tree)
    tree[:result] ? [tree[:result]] : types(tree.fetch(:yes)) + types(tree.fetch(:no))
  end

  def self.type(tree)
    values = types(tree).uniq
    values = values - %w[true false] + ["bool"] if values.include?("true") && values.include?("false")
    values.sort.join(" | ")
  end

  def self.conditions(tree)
    return [] if tree[:result]
    [tree.slice(:argument, :variable)] + conditions(tree.fetch(:yes)) + conditions(tree.fetch(:no))
  end
end

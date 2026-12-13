# frozen_string_literal: true

# Recognize direct, parameterless ordering lambdas. Use only column names
# present on the reflected target and preserve the supplied keyword values.
require "prism"

module ScopeRules
  def self.keywords(node)
    raise "Expected literal options" unless node.is_a?(Prism::KeywordHashNode)
    result = {}
    node.elements.each do |pair|
      raise unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode)
      key = pair.key.unescaped
      raise if result.key?(key) || !key.match?(/\A[a-z_]\w*\z/)
      result[key] = pair.value
    end
    result
  end

  def self.ordering(node, columns)
    raise unless node.is_a?(Prism::LambdaNode) && !node.parameters && node.body&.body&.one?
    call = node.body.body.first
    raise unless call.is_a?(Prism::CallNode) && !call.receiver && call.name == :order &&
                 !call.block && call.arguments&.arguments&.one?
    arg = call.arguments.arguments.first
    if arg.is_a?(Prism::SymbolNode)
      column = arg.unescaped
      signature = ":#{column}"
    else
      pairs = keywords(arg)
      raise unless pairs.one?
      column, dir = pairs.first
      raise unless dir.is_a?(Prism::SymbolNode) && %w[asc desc].include?(dir.unescaped)
      signature = "#{column}: :#{dir.unescaped}"
    end
    raise "Unknown target column" unless column.match?(/\A[a-z_]\w*\z/) && columns.include?(column)
    signature
  end

  def self.infer(call, binding)
    raise unless %i[has_one has_many].include?(call.name) && !call.receiver && !call.block
    args = call.arguments.arguments
    raise unless args.size == 3 && args.first.is_a?(Prism::SymbolNode)
    name = args.first.unescaped
    model = binding.fetch("target")
    raise unless name.match?(/\A[a-z_]\w*\z/) && name == binding.fetch("association") && model.match?(/\A[A-Z]\w*\z/)
    raise unless binding.fetch("macro") == call.name.to_s
    order = ordering(args[1], binding.fetch("columns"))
    relation = "::#{model}::_ByPlacement"
    result = "::ActiveRecord::Relation & #{relation}"
    slots = [":#{name}", "^() [self: #{result}] -> ((#{result}) | nil | false)"]
    keywords(args.last).each do |key, value|
      case key
      when "extend"
        raise unless value.is_a?(Prism::ConstantReadNode) && binding.fetch("extensions") == [value.slice]
        slots << "extend: singleton(::#{value.slice})"
      when "class_name"
        raise unless value.is_a?(Prism::StringNode) && value.unescaped == model
        slots << "class_name: #{model.inspect}"
      when "dependent"
        raise unless value.is_a?(Prism::SymbolNode) && value.unescaped == binding.fetch("dependent") &&
                     value.unescaped.match?(/\A[a-z_]\w*\z/)
        slots << "dependent: :#{value.unescaped}"
      else raise "Unsupported option"
      end
    end
    { command: "(#{slots.join(', ')}) -> void", relation:, order: "(#{order}) -> (#{result})" }
  end
end

# frozen_string_literal: true

require_relative "local_returns"

module IndexedReturns
  def self.lookup(node)
    return unless node.is_a?(Prism::CallNode) && node.name == :[] &&
                  !node.block && !node.safe_navigation? && node.arguments&.arguments&.one?
    index = node.arguments.arguments.first
    receiver = node.receiver
    return unless index.is_a?(Prism::IntegerNode) && (-2_147_483_648..2_147_483_647).cover?(index.value)
    return unless receiver.is_a?(Prism::LocalVariableReadNode) && receiver.depth.zero? &&
                  LocalReturns::LOCAL_NAME.match?(receiver.name)
    { local: receiver.name.to_s, index: index.value }
  end

  def self.infer(node, formals)
    return if formals.empty? || !node.body.is_a?(Prism::StatementsNode)
    if node.body.body.one?
      expression = node.body.body.first
      if expression.is_a?(Prism::ReturnNode)
        args = expression.arguments&.arguments
        return unless args&.one?
        expression = args.first
      end
      pick = LocalReturns.indexed_term(expression) or return
      value = LocalReturns.resolve(pick, LocalReturns.initial(formals)) or return
      arrays = LocalReturns.required_arrays(pick, value).uniq
      return result(value, arrays, line: expression.location.start_line, writes: [], output: pick)
    end

    flow = LocalReturns.infer(node, formals, indexing: true) or return
    result(flow.fetch(:result), flow.fetch(:arrays), **flow.slice(:writes, :output, :line))
  end

  def self.result(value, arrays, **flow)
    return unless arrays.one?
    slot = arrays.first
    if value.key?(:index)
      return unless value.fetch(:slot) == slot
      value.merge(flow)
    elsif value.key?(:tuple)
      picks = value.fetch(:tuple)
      return unless picks.all? { _1.fetch(:slot) == slot }
      { slot:, indices: picks.map { _1.fetch(:index) }, **flow }
    end
  end

  def self.result_type(fact)
    indices = fact[:indices]
    indices ? "[#{Array.new(indices.size, 'A?').join(', ')}]" : "A?"
  end

  def self.function(slot, arity, result: "A?")
    raise "Invalid array argument" unless (0...arity).cover?(slot)
    args = Array.new(arity, "top")
    args[slot] = "::Array[A]"
    "[A] (#{args.join(', ')}) -> #{result}"
  end
end

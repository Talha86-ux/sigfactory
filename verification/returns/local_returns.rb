# frozen_string_literal: true

require_relative "branch_returns"

module LocalReturns
  LOCAL_NAME = /\A[a-zA-Z_]\w*\z/

  def self.term(node, indexing: false)
    if node.is_a?(Prism::LocalVariableReadNode) && node.depth.zero?
      name = node.name.to_s
      { local: name } if LOCAL_NAME.match?(name)
    elsif indexing && (lookup = IndexedReturns.lookup(node))
      lookup
    elsif (type = BranchReturns::TYPES[node.class])
      { type: }
    end
  end

  def self.indexed_term(node)
    return term(node, indexing: true) unless node.is_a?(Prism::ArrayNode)
    return if node.elements.empty?
    items = node.elements.map { term(_1, indexing: true) }
    { tuple: items } if items.all? { _1 && _1.key?(:local) }
  end

  def self.initial(formals)
    formals.each_with_index.to_h { |name, slot| [name, { slot: }] }
  end

  def self.required_arrays(term, result)
    if term.key?(:tuple)
      term.fetch(:tuple).zip(result.fetch(:tuple)).flat_map { |source, value| required_arrays(source, value) }
    elsif term.key?(:index)
      [result.fetch(:slot)]
    else
      []
    end
  end

  def self.resolve(term, bindings)
    if term.key?(:tuple)
      values = term.fetch(:tuple).map { resolve(_1, bindings) }
      return { tuple: values } if values.all? { _1 && _1.key?(:index) }
      return
    end
    return term unless term.key?(:local)
    value = bindings[term.fetch(:local)]
    return value unless term.key?(:index)
    return unless value&.key?(:slot) && !value.key?(:index)
    { slot: value.fetch(:slot), index: term.fetch(:index) }
  end

  def self.infer(node, formals, indexing: false)
    return unless formals.all? { LOCAL_NAME.match?(_1) }
    return unless node.body.is_a?(Prism::StatementsNode) && node.body.body.size > 1
    *prefix, tail = node.body.body
    bindings = initial(formals)
    arrays = []
    writes = prefix.map do |statement|
      return unless statement.is_a?(Prism::LocalVariableWriteNode) && statement.depth.zero?
      source = indexing ? indexed_term(statement.value) : term(statement.value)
      return unless source
      value = resolve(source, bindings) or return
      arrays.concat(required_arrays(source, value)) if indexing
      target = statement.name.to_s
      return unless LOCAL_NAME.match?(target)
      bindings[target] = value
      { target:, source:, line: statement.location.start_line }
    end
    if tail.is_a?(Prism::ReturnNode)
      arguments = tail.arguments&.arguments
      return unless arguments&.one?
      tail = arguments.first
    end
    output = indexing ? indexed_term(tail) : term(tail)
    return unless output && (indexing || output.key?(:local))
    result = resolve(output, bindings) or return

    arrays.concat(required_arrays(output, result)) if indexing
    evidence = { writes:, output:, result:, line: tail.location.start_line }
    evidence[:arrays] = arrays.uniq.sort if indexing
    evidence
  end
end

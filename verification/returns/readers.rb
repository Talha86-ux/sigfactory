# frozen_string_literal: true

# Infer a narrow class of readers. Each conclusion is local to one class or module body.
require "prism"

require_relative "branch_returns"
require_relative "tuple_returns"
require_relative "record_returns"
require_relative "local_returns"
require_relative "indexed_returns"

module Readers
  TYPES = BranchReturns::TYPES

  def self.find(program)
    results = {}
    visit(program.statements, [], results)
    results.compact
  end

  def self.visit(statements, nesting, results)
    return unless statements.is_a?(Prism::StatementsNode)

    statements.body.each do |mod|
      next unless mod.is_a?(Prism::ClassNode) || mod.is_a?(Prism::ModuleNode)
      next unless mod.constant_path.is_a?(Prism::ConstantReadNode) && mod.body.is_a?(Prism::StatementsNode)

      path = nesting + [mod.constant_path.name.to_s]
      visit(mod.body, path, results)
      writes = mod.body.body.grep(Prism::ConstantWriteNode).group_by(&:name)
      mod.body.body.grep(Prism::DefNode).each do |node|
        next unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)

        key = [path.join("::"), !node.receiver.nil?, node.name.to_s]
        results[key] = results.key?(key) ? nil : infer(node, writes)
      end
    end
  end

  def self.infer(node, writes)
    return unless node.name.to_s.match?(/\A[a-z_]\w*[!?]?\z/)
    evidence = { line: node.location.start_line, assumptions: ["definition active and public", "no replacement or prepend"] }
    evidence[:assumptions] << "receiver dispatches to this implementation" unless node.receiver
    formals = []
    if node.parameters
      params = node.parameters.compact_child_nodes
      required = node.parameters.requireds
      optional = node.parameters.optionals
      keywords = node.parameters.keywords
      return unless params.any? && params == required + optional + keywords
      return unless required.all? { _1.is_a?(Prism::RequiredParameterNode) }
      return unless optional.all? { TYPES.key?(_1.value.class) }
      unless optional.empty?
        evidence[:optional_defaults] = optional.to_h { [_1.name.to_s, { line: _1.value.location.start_line, type: TYPES.fetch(_1.value.class) }] }
      end
      unless keywords.empty?
        required_keys, optional_keys = keywords.partition { _1.is_a?(Prism::RequiredKeywordParameterNode) }
        return unless keywords.all? { _1.name.match?(/\A[a-zA-Z_]\w*\z/) }
        return unless optional_keys.all? { _1.is_a?(Prism::OptionalKeywordParameterNode) && TYPES.key?(_1.value.class) }
        evidence[:keywords] = (required_keys + optional_keys).to_h do |param|
          if param.is_a?(Prism::RequiredKeywordParameterNode)
            [param.name.to_s, { kind: "keyreq", line: param.location.start_line }]
          else
            [param.name.to_s, { kind: "key", line: param.value.location.start_line, type: TYPES.fetch(param.value.class) }]
          end
        end
      end
      formals = (required + optional).map(&:name)
      return unless formals.uniq.size == formals.size
      evidence[:formals] = formals.map(&:to_s)
    end
    return evidence.merge(type: "nil", empty_body: true) unless node.body
    if !evidence[:optional_defaults] && !evidence[:keywords]
      indexed = IndexedReturns.infer(node, formals.map(&:to_s))
      if indexed
        evidence[:assumptions] << "array argument uses the ordinary Array#[] implementation"
        return evidence.merge(type: IndexedReturns.result_type(indexed), indexed:)
      end
      flow = LocalReturns.infer(node, formals.map(&:to_s))
      if flow
        result = flow.fetch(:result)
        return result.key?(:slot) ? evidence.merge(type: "T", projection: result[:slot], flow:) : evidence.merge(type: result[:type], flow:)
      end
      tree = BranchReturns.find(node, formals.map(&:to_s))
      return evidence.merge(type: BranchReturns.type(tree), branches: tree) if tree
    end
    return unless node.body.is_a?(Prism::StatementsNode) && node.body.body.one?

    expression = node.body.body.first
    if !evidence[:optional_defaults] && !evidence[:keywords]
      items = TupleReturns.infer(expression, formals.map(&:to_s))
      return evidence.merge(type: TupleReturns.type(items), tuple: items) if items
      fields = RecordReturns.infer(expression, formals.map(&:to_s))
      return evidence.merge(type: RecordReturns.type(fields), record: fields) if fields
    end
    if expression.is_a?(Prism::ReturnNode)
      arguments = expression.arguments&.arguments || []
      return evidence.merge(type: "nil") if arguments.empty?
      return unless arguments.one?
      expression = arguments.first
    end
    fixed_positionals = !evidence[:optional_defaults] && !evidence[:keywords]
    if fixed_positionals && expression.is_a?(Prism::LocalVariableReadNode) && expression.depth.zero?
      position = formals.index(expression.name)
      return evidence.merge(type: "T", projection: position) if position
    end
    return evidence.merge(type: "self", receiver: true) if fixed_positionals && expression.is_a?(Prism::SelfNode)

    if expression.is_a?(Prism::ConstantReadNode)
      return unless formals.empty? && !evidence[:keywords]
      definitions = writes[expression.name]
      return unless definitions&.one? && definitions.first.location.start_offset < node.location.start_offset

      evidence[:constant] = expression.name.to_s
      evidence[:assignment] = definitions.first.location.start_line
      evidence[:assumptions] << "constant retains its assigned value"
      expression = definitions.first.value
    end
    type = TYPES[expression.class]
    evidence.merge(type:) if type
  end

  # The same variable occurs in precisely one positional slot and the result.
  def self.parameters(evidence)
    defaults = evidence.fetch(:optional_defaults, {})
    positional = evidence.fetch(:formals, []).map { |name| [defaults.key?(name) ? "opt" : "req", name] }
    positional + evidence.fetch(:keywords, {}).map { |name, info| [info.fetch(:kind), name] }
  end

  def self.function(type, projection, arity, optional: 0, keywords: {}, tuple: nil, record: nil, indexed: nil)
    return IndexedReturns.function(indexed, arity, result: type) if indexed
    return RecordReturns.function(record, arity) if record
    return TupleReturns.function(tuple, arity) if tuple
    raise "Invalid optional arity" unless (0..arity).cover?(optional)
    if projection.nil?
      arguments = Array.new(arity - optional, "top") + Array.new(optional, "?top")
      keywords.each { |name, info| arguments << "#{'?' if info == 'key'}#{name}: top" }
      result = type.include?(" | ") ? "(#{type})" : type
      return "(#{arguments.join(', ')}) -> #{result}"
    end
    raise "Unsupported optional projection" unless optional.zero? && keywords.empty?
    raise "Invalid projection" unless type == "T" && (0...arity).cover?(projection)

    arguments = Array.new(arity, "top")
    arguments[projection] = type
    "[T] (#{arguments.join(', ')}) -> T"
  end

  def self.signature(method)
    evidence = method.fetch(:evidence)
    function = function(evidence.fetch(:type), evidence[:projection], evidence.fetch(:formals, []).size,
                        optional: evidence.fetch(:optional_defaults, {}).size,
                        keywords: evidence.fetch(:keywords, {}).transform_values { _1.fetch(:kind) }, tuple: evidence[:tuple], record: evidence[:record], indexed: evidence.dig(:indexed, :slot))
    prefix = method.fetch(:singleton) ? "self." : ""
    "#{method.fetch(:kind)} ::#{method.fetch(:owner)}\n  def #{prefix}#{method.fetch(:name)}: #{function}\nend\n"
  end
end

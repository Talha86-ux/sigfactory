# frozen_string_literal: true

require_relative "../models/portable_schema"
require_relative "portable_objects"

# Refine only a checker copy. In the supported prefix, every path to
# max_by follows the nonempty branch and preserves the tally hash.
module PortableTally
  ELEMENT = /\A::(?:String|Integer|Symbol)\z/

  def self.call?(node, receiver, name)
    node.is_a?(Prism::CallNode) && node.name == name && !node.safe_navigation? &&
      node.receiver.is_a?(Prism::LocalVariableReadNode) && node.receiver.name == receiver &&
      node.receiver.depth.zero?
  end

  def self.returns?(node)
    node.is_a?(Prism::IfNode) && !node.subsequent &&
      node.statements&.body&.one? && node.statements.body.first.is_a?(Prism::ReturnNode)
  end

  def self.read_only_test?(node, arrays, hashes)
    case node
    when Prism::AndNode, Prism::OrNode
      read_only_test?(node.left, arrays, hashes) && read_only_test?(node.right, arrays, hashes)
    when Prism::CallNode
      receiver = node.receiver
      args = node.arguments&.arguments
      node.block.nil? && !node.safe_navigation? && %i[== > >= < <=].include?(node.name) &&
        args&.one? && args.first.is_a?(Prism::IntegerNode) && receiver.is_a?(Prism::CallNode) &&
        (arrays + hashes).any? { call?(receiver, _1, :size) && !receiver.arguments && !receiver.block }
    else
      false
    end
  end

  def self.harmless?(node, input, hash)
    if returns?(node)
      read_only_test?(node.predicate, [input], [hash])
    elsif node.is_a?(Prism::LocalVariableWriteNode)
      ![input, hash].include?(node.name) && node.value.is_a?(Prism::ArrayNode) && node.value.elements.empty?
    else
      false
    end
  end

  def self.max_by?(node, hash)
    return false unless node.is_a?(Prism::MultiWriteNode) && !node.rest && node.rights.empty? &&
                        node.lefts.size == 2 && node.lefts.all? { _1.is_a?(Prism::LocalVariableTargetNode) }
    value = node.value
    return false unless call?(value, hash, :max_by) && !value.arguments && value.block.is_a?(Prism::BlockNode)
    block = value.block
    params = block.parameters
    return false unless params.is_a?(Prism::BlockParametersNode) && params.locals.empty?
    args = params.parameters
    return false unless args&.requireds&.size == 2 && args.compact_child_nodes.all? { _1.is_a?(Prism::RequiredParameterNode) }
    read = block.body&.body&.first if block.body.is_a?(Prism::StatementsNode) && block.body.body.one?
    read.is_a?(Prism::LocalVariableReadNode) && read.name == args.requireds.last.name && read.depth.zero?
  end

  def self.extract(helper, element)
    return unless helper && helper.body.is_a?(Prism::StatementsNode)
    input = PortableObjects.parameter(helper)
    guard, tally, *tail = helper.body.body
    return unless input && returns?(guard) && call?(guard.predicate, input, :empty?) &&
                  !guard.predicate.arguments && !guard.predicate.block
    return unless tally.is_a?(Prism::LocalVariableWriteNode) && tally.name != input &&
                  call?(tally.value, input, :tally) && !tally.value.arguments && !tally.value.block
    tail.each do |statement|
      if max_by?(statement, tally.name)
        return { line: statement.location.end_line, column: statement.location.end_column,
                 guard: guard.location.start_line, tally: tally.location.start_line,
                 variables: statement.lefts.map { _1.name.to_s }, type: "[#{element}, ::Integer]" }
      end
      break unless harmless?(statement, input, tally.name)
    end
    nil
  end

  def self.annotate(files, objects)
    copies = files.dup
    facts = objects.filter_map do |row|
      element = row[:input][/\A::Array\[(.+)\]\z/, 1]
      next unless element && ELEMENT.match?(element)
      path = row.fetch(:path)
      original = copies.fetch(path)
      klass = PortableSchema.parse(original).grep(Prism::ClassNode).find { _1.constant_path.slice == row[:owner] }
      helper = klass&.body&.body&.grep(Prism::DefNode)&.find { _1.name.to_s == row[:helper] }
      fact = extract(helper, element) or next
      lines = original.lines
      line = lines.fetch(fact[:line] - 1)
      next unless line.byteslice(fact[:column]..).strip.empty?
      line.sub!(/(?=\r?\n|\z)/, " #: #{fact[:type]}")
      copies[path] = lines.join
      fact.merge(path:, owner: row[:owner], helper: row[:helper])
    end
    [copies, { facts:, assumptions: ["ordinary Array, Hash and Enumerable dispatch with a homogeneous input",
      "no external mutation between the guard and tally or on the fresh hash"] }]
  end
end

# frozen_string_literal: true
require "prism"

module ReaderMaps
  module_function

  def plain(node)
    Prism::CallNode === node && !node.safe_navigation? && !node.block && !node.arguments
  end

  def string_chain(fn)
    return unless Prism::StatementsNode === fn.body && fn.body.body.one? &&
      fn.parameters&.requireds&.one? && Prism::RequiredParameterNode === fn.parameters.requireds.first
    node = fn.body.body.first
    while plain(node) && %i[downcase upcase strip].include?(node.name)
      node = node.receiver
    end
    plain(node) && node.name == :to_s && Prism::LocalVariableReadNode === node.receiver &&
      node.receiver.name == fn.parameters.requireds.first.name
  end

  def block_value(call)
    return unless Prism::CallNode === call && !call.safe_navigation? && call.name == :map &&
      !call.arguments && Prism::BlockNode === call.block && Prism::StatementsNode === call.block.body &&
      call.block.body.body.one?
    call.block.body.body.first
  end

  def infer(klass)
    return {} unless Prism::StatementsNode === klass.body
    body = klass.body.body
    defs = body.grep(Prism::DefNode).reject(&:receiver).group_by(&:name).select { |_,fs| fs.size == 1 }.transform_values(&:first)
    init = defs[:initialize]
    return {} unless init && Prism::StatementsNode === init.body
    readers = body.grep(Prism::CallNode).select { _1.name == :attr_reader && !_1.receiver }.flat_map do |node|
      node.arguments.arguments.grep(Prism::SymbolNode).map(&:unescaped)
    end
    found = {}
    init.body.body.grep(Prism::InstanceVariableWriteNode).each do |write|
      field = write.name.to_s.delete_prefix("@")
      next unless readers.include?(field) && !defs.key?(field.to_sym)
      nodes = [klass]
      nodes.each { nodes.concat(_1.compact_child_nodes) }
      writes = nodes.select { |n| n.type.to_s.start_with?("instance_variable") && n.type != :instance_variable_read_node && n.name == write.name }
      next unless writes == [write]
      expr = block_value(write.value)
      next unless Prism::CallNode === expr && !expr.receiver && !expr.block && expr.arguments&.arguments&.one?
      next unless Prism::LocalVariableReadNode === expr.arguments.arguments.first
      arr = write.value.receiver
      next unless Prism::CallNode === arr && arr.name == :Array && !arr.receiver && !arr.block && arr.arguments&.arguments&.one?
      normalize = defs[expr.name]
      next unless normalize && string_chain(normalize)
      found[expr.name] = ["::String",normalize.slice]
      # attr_reader exposes the mutable receiver, so only its outer Array shape survives.
      defs.each do |name,fn|
        next unless Prism::StatementsNode === fn.body && fn.body.body.one?
        map = fn.body.body.first
        literal = block_value(map)
        next unless Prism::InterpolatedStringNode === literal && plain(map.receiver) &&
          !map.receiver.receiver && map.receiver.name.to_s == field
        next if literal.breadth_first_search { |n| %i[return_node next_node break_node yield_node].include?(n.type) }
        found[name] = ["::Array[::String]",fn.slice,{reader:field,write:write.slice,element:"unknown after escape"}]
      end
    end
    found
  end
end

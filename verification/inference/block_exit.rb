# frozen_string_literal: true
require "prism"

module BlockExit
  module_function

  def project(fn,param,type,base)
    tail = fn.body.body.last
    return unless Prism::CallNode === tail && tail.name == :each && Prism::BlockNode === tail.block
    return if fn.body.breadth_first_search do |n|
      %i[return_node break_node yield_node].include?(n.type) ||
        (n.respond_to?(:name) && n.name == param && n.type.to_s.start_with?("local_variable") && n.type != :local_variable_read_node)
    end
    chain = []
    node = tail
    while Prism::CallNode === node
      return if node.arguments || node.safe_navigation? || (node != tail && node.block)
      chain.unshift(node)
      node = node.receiver
    end
    return unless Prism::LocalVariableReadNode === node && node.name == param
    contracts = chain.map do |call|
      return unless /\A::[A-Z]\w*(?:::[A-Z]\w*)*\z/.match?(type)
      key = [type.delete_prefix("::"),"instance",call.name.to_s]
      members = base[key]
      return unless members&.one? && !members.first.overloading?
      methods = members.first.overloads.map(&:method_type).select do |m|
        m.type.is_a?(RBS::Types::Function) && m.type.required_positionals.empty? &&
          m.type.trailing_positionals.empty? && m.type.required_keywords.empty? &&
          (call.block ? m.block : !m.block&.required)
      end
      return unless methods.one?
      method = methods.first
      type = method.type.return_type.to_s
      {key:,signature:method.to_s,offset:call.location.end_offset}
    end
    return unless type.match?(/\A::Array\[::[A-Z]\w*(?:::[A-Z]\w*)*\]\z/)
    {contracts:,result:type,assumes:"generated block overload; no break or nonlocal return, stable receiver and dispatch"}
  end

  def forward(rows,sources,base,evidence)
    loop do
      prior = evidence.dup
      rows.each do |row|
        owner,kind,name = key = row[:key]
        next unless kind == "singleton" && row[:before] == :unknown_return && base[key]&.one?
        next if prior.any? { _1[:key] == key }
        defs = sources.fetch(row[:file]).grep(Prism::DefNode).select { _1.location.start_line == row[:line] && _1.name.to_s == name }
        next unless defs.one? && Prism::StatementsNode === defs.first.body
        fn = defs.first
        next if fn.body.breadth_first_search { |n| %i[return_node break_node yield_node].include?(n.type) }
        call = fn.body.body.last
        next unless Prism::CallNode === call && !call.receiver && !call.block
        target = [owner,kind,call.name.to_s]
        source = prior.find { _1[:key] == target }
        next unless source && source[:origin][:array_exit]
        path = source[:origin][:array_exit]
        yield key,fn,{array_exit:path,depends:target,offset:call.location.start_offset,
          assumes:"implicit singleton call dispatches to derived method, no overrides"}
      end
      break if prior.size == evidence.size
    end
  end
end

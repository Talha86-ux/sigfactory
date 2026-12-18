# frozen_string_literal: true
require "prism"

module LockYield
  module_function
  def guarded(fn,owner,base)
    return unless Prism::StatementsNode === fn.body && fn.body.body.one?
    call = fn.body.body.first
    return unless Prism::CallNode === call && !call.receiver && !call.arguments && Prism::BlockNode === call.block &&
      !call.block.parameters && Prism::StatementsNode === call.block.body
    return if call.block.breadth_first_search { |n| %i[return_node break_node next_node yield_node].include?(n.type) }
    guard = call.block.body.body.last
    return unless (Prism::IfNode === guard || Prism::UnlessNode === guard) && guard.statements&.body&.one?
    return if Prism::IfNode === guard ? guard.subsequent : guard.else_clause
    expr = guard.statements.body.first
    return unless Prism::CallNode === expr && !expr.receiver && !expr.arguments && !expr.block
    key = [owner,"instance",expr.name.to_s]
    members = base[key]
    return unless members&.one? && members.first.overloads.one? && !members.first.overloading?
    signature = members.first.overloads.first.method_type
    result = signature.type.return_type.to_s
    return unless %w[bool ::Integer ::String ::Symbol].include?(result)
    {wrapper:call.name.to_s,key:,signature:signature.to_s,result:result+"?",guard:guard.location.start_offset,
      assumes:"stable implicit dispatch, guard miss nil and rollback nil; block lexical self unchanged"}
  end

  def bind(owner,reader,path,sources,facts)
    macros = sources.fetch(path).grep(Prism::DefNode).select do |fn|
      param = fn.parameters&.requireds&.first
      next unless Prism::RequiredParameterNode === param && Prism::StatementsNode === fn.body
      fn.body.body.any? do |node|
        next unless Prism::CallNode === node && !node.receiver && node.name == :define_method &&
          node.arguments&.arguments&.first&.slice == ":#{reader}" && Prism::BlockNode === node.block &&
          !node.block.parameters && Prism::StatementsNode === node.block.body && node.block.body.body.one?
        send = node.block.body.body.first
        Prism::CallNode === send && send.name == :send && !send.receiver && !send.block &&
          send.arguments&.arguments&.one? && send.arguments.arguments.first.slice == param.name.to_s
      end
    end
    return unless macros.one?
    name = macros.first.name.to_s
    hosts = facts["namespaces"].select { |ns| ns["includes"]&.include?(owner) }
    return if hosts.empty?
    hosts.map do |host|
      model = facts["models"].find { _1["name"] == host["name"] }
      return unless model && model.dig("class_method_owners",name,"owner") == "#{owner}::ClassMethods"
      return unless host["defined_methods"].one? { _1["name"] == reader && !_1["singleton"] }
      sites = sources.fetch(model["path"],[]).grep(Prism::CallNode).select { !_1.receiver && _1.name.to_s == name }
      return unless sites.one?
      symbol = sites.first.arguments&.arguments&.first
      return unless Prism::SymbolNode === symbol
      assoc = model["associations"].select { _1["name"] == symbol.unescaped && _1["macro"] == "belongs_to" }
      return unless assoc.one? && facts["models"].any? { _1["name"] == assoc.first["model"] }
      {host:host["name"],macro:macros.first.slice,site:sites.first.slice,association:assoc.first}
    end
  end

  def project(fn)
    return unless fn.parameters&.block && fn.parameters.compact_child_nodes.one? &&
      Prism::StatementsNode === fn.body && fn.body.body.one?
    call = fn.body.body.first
    return unless Prism::CallNode === call && call.name == :with_lock && !call.safe_navigation? && !call.arguments &&
      Prism::BlockArgumentNode === call.block && Prism::LocalVariableReadNode === call.block.expression &&
      call.block.expression.name == fn.parameters.block.name
    receiver = call.receiver
    return unless Prism::CallNode === receiver && !receiver.receiver && !receiver.arguments && !receiver.block
    receiver.name.to_s
  end

  def callback(fn)
    return if fn.parameters || !(Prism::StatementsNode === fn.body && fn.body.body.one?)
    tail = fn.body.body.first
    return unless Prism::CallNode === tail && !tail.receiver && !tail.arguments && Prism::BlockNode === tail.block &&
      !tail.block.parameters && Prism::StatementsNode === tail.block.body
    body = tail.block.body.body
    return unless Prism::YieldNode === body.last && !body.last.arguments
    return unless body[0...-1].all? { |n| Prism::CallNode === n && !n.receiver && !n.arguments && !n.block }
    tail.name.to_s
  end
end

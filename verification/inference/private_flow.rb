# frozen_string_literal: true
require_relative "short_exits"
require_relative "block_exit"

module PrivateFlow
  module_function
  def project(fn,param,type,base)
    return unless fn.body.body.one?
    node = fn.body.body.first
    chain = []
    while Prism::CallNode === node
      return if node.block || node.safe_navigation? || node.arguments&.breadth_first_search { |n| %i[return_node block_node yield_node].include?(n.type) || n.type.to_s.start_with?("local_variable") && n.type != :local_variable_read_node }
      chain.unshift(node)
      node = node.receiver
    end
    return unless Prism::LocalVariableReadNode === node && node.name == param && chain.any?
    contracts = chain.map do |call|
      return unless /\A::[A-Z]\w*(?:::[A-Z]\w*)*\z/.match?(type)
      key = [type.delete_prefix("::"),"instance",call.name.to_s]
      members = base[key]
      return unless members.one? && members.first.overloads.one? && !members.first.overloading?
      method = members.first.overloads.first.method_type
      type = method.type.return_type.to_s
      return unless /\A::[A-Z]\w*(?:::[A-Z]\w*)*\??\z/.match?(type)
      {key:,signature:method.to_s,offset:call.location.end_offset}
    end
    {contracts:,result:type}
  end


  def solve(rows,sources,base,indexes)
    return {} unless indexes.size == 2
    calls = Hash.new { |h,k| h[k] = [] }
    sources.each do |path,nodes|
      nodes.grep(Prism::CallNode).each { |n| calls[n.name.to_s] << [path,n] }
    end
    defs = {}
    rows.each do |r|
      key = r[:key]
      next unless key[1] == "singleton" && base[key]&.one?
      fn = sources.fetch(r[:file]).grep(Prism::DefNode).select { _1.location.start_line == r[:line] && _1.name.to_s == key.last }
      next unless fn.one? && Prism::StatementsNode === fn.first.body
      defs[key] = [r[:file],fn.first]
    end
    results = {}
    loop do
      old = results.dup
      defs.each do |key,(path,fn)|
        next if old.key?(key)
        member = base[key].first
        next unless member.visibility == :private && member.overloads.one?
        formal = fn.parameters&.requireds&.first
        next unless Prism::RequiredParameterNode === formal
        sites = calls[key.last]
        next if sites.empty?
        edges = sites.map do |file,node|
          next unless file == path && !node.receiver
          arg = node.arguments&.arguments&.first
          next unless Prism::LocalVariableReadNode === arg
          hit = ShortExits.witness(node,path,indexes)
          next unless hit && hit[:call]["method_decls"] == ["::#{key.first}.#{key.last}"]
          parents = defs.select { |k,(p,f)| p == path && k.first == key.first &&
            f.location.start_offset < node.location.start_offset && f.location.end_offset >= node.location.end_offset }
          next unless parents.one?
          parent,(_,caller) = parents.first
          local = arg.name
          nodes = [caller]
          nodes.each { nodes.concat(_1.compact_child_nodes) }
          writes = nodes.select { |n| n.respond_to?(:name) && n.name == local && n.type.to_s.start_with?("local_variable") && !n.is_a?(Prism::LocalVariableReadNode) }
          next if nodes.any? { |n| n.type == :block_local_variable_node || (n.type == :block_parameters_node && n.slice.match?(/\b#{Regexp.escape(local.to_s)}\b/)) }
          if writes.empty?
            src = old[parent]
            next unless src && src[:param] == local
            {hit:,parent:,type:src[:type]}
          elsif writes.one? && writes.first.equal?(caller.body.body.first) && Prism::LocalVariableWriteNode === writes.first &&
              writes.first.location.end_offset < arg.location.start_offset && Prism::CallNode === writes.first.value
            seed = ShortExits.witness(writes.first.value,path,indexes)
            next unless seed && /\A::[A-Z]\w*(?:::[A-Z]\w*)*\z/.match?(seed[:call]["return_type"])
            {hit:,parent:,seed:,type:seed[:call]["return_type"]}
          end
        end
        next if edges.any?(&:nil?) || !edges.map { _1[:type] }.uniq.one?
        projection = project(fn,formal.name,edges.first[:type],base)
        array_exit = BlockExit.project(fn,formal.name,edges.first[:type],base) unless ENV["REVOKE"] == "each"
        results[key] = {projection:,array_exit:,param:formal.name,type:edges.first[:type],edges:,
          assumes:"all private singleton callers are direct app calls; no send, callback, external entry, rebinding or dynamic override; paired baseline dispatch"}
      end
      break if old.size == results.size
    end
    results
  end
end

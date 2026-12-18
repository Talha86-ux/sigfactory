# frozen_string_literal: true
require_relative "short_exits"

module ParallelInputs
  module_function
  def array_result(fn,path,indexes,members)
    return unless indexes.size == 2 && Prism::StatementsNode === fn.body && fn.body.body.one?
    literal = fn.body.body.first
    return unless Prism::ArrayNode === literal && literal.elements.any?
    elements = []
    inputs = literal.elements.map do |expr|
      return unless Prism::CallNode === expr && !expr.block && !expr.arguments && !expr.safe_navigation? &&
        Prism::LocalVariableReadNode === expr.receiver && expr.receiver.name == fn.parameters.requireds.first.name
      pair = indexes.map { ShortExits.witness(expr,path,[_1]) }
      return if pair.any?(&:nil?)
      return unless pair.map { _1[:call]["method_decls"].sort }.uniq.one?
      types = pair.map do |hit|
        receiver = hit[:call]["receiver_type"]
        return unless receiver.start_with?("(") && receiver.end_with?(")") && receiver[1...-1].split(" | ").sort == members
        type = hit[:call]["return_type"]
        return unless type.match?(/\A\((?:::([A-Z]\w*) \| nil|nil \| ::([A-Z]\w*))\)\z/)
        type.delete("()").split(" | ").reject { _1 == "nil" }.first
      end
      return unless types.uniq.one?
      elements << types.first
      pair
    end
    return unless elements.uniq.one?
    {inputs:,result:"::Array[#{elements.first}?]",assumes:"baseline paired reports after argument overlay, standard reader contracts, fresh literal at return"}
  end

  def value(write)
    case write
    when Prism::LocalVariableWriteNode
      [write.value,0]
    when Prism::MultiWriteNode
      return unless !write.rest && write.rights.empty? && Prism::ArrayNode === write.value &&
        write.value.elements.size == write.lefts.size && write.lefts.all? { Prism::LocalVariableTargetNode === _1 } &&
        write.value.elements.none? { Prism::SplatNode === _1 }
      yield write if block_given?
    end
  end

  def origin(fn,site,local)
    nodes = [fn]
    nodes.each { nodes.concat(_1.compact_child_nodes) }
    return if nodes.any? { |n| Prism::BlockNode === n || Prism::LambdaNode === n }
    writes = nodes.select { |n| n.respond_to?(:name) && n.name == local &&
      n.type.to_s.start_with?("local_variable") && n.type != :local_variable_read_node }
    return unless writes.one?
    parents = nodes.flat_map { |n| n.compact_child_nodes.map { |c| [c,n] } }.to_h
    write = writes.first
    write = parents[write] if Prism::LocalVariableTargetNode === write
    scope = parents[write]
    return unless Prism::StatementsNode === scope && scope.body.first == write &&
      scope.body.drop(1).any? { |n| n.location.start_offset <= site.location.start_offset && n.location.end_offset >= site.location.end_offset }
    value(write) do |tuple|
      index = tuple.lefts.index { _1.name == local }
      [tuple.value.elements.fetch(index),index]
    end
  end

  def solve(rows,sources,base,indexes)
    return {} unless indexes.size == 2
    calls = sources.flat_map { |path,nodes| nodes.grep(Prism::CallNode).map { [path,_1] } }.group_by { |_,n| n.name.to_s }
    rows.filter_map do |row|
      owner,kind,name = key = row[:key]
      next unless kind == "instance" && base[key]&.one? && calls.key?(name)
      member = base[key].first
      next unless member.visibility == :private && member.overloads.one?
      before = member.overloads.first.method_type.to_s
      next unless before.match?(/\A\(untyped \w+\)/)
      edges = calls[name].map do |path,site|
        next unless path == row[:file] && !site.receiver && site.arguments&.arguments&.one?
        local = site.arguments.arguments.first
        next unless Prism::LocalVariableReadNode === local
        hit = ShortExits.witness(site,path,indexes)
        next unless hit && hit[:call]["method_decls"] == ["::#{owner}##{name}"]
        parents = sources[path].grep(Prism::DefNode).select { _1.location.start_offset < site.location.start_offset && _1.location.end_offset >= site.location.end_offset }
        next unless parents.one?
        expr,index = origin(parents.first,site,local.name)
        next unless Prism::CallNode === expr && !expr.safe_navigation? && !expr.block
        seeds = indexes.map { ShortExits.witness(expr,path,[_1]) }
        next if seeds.any?(&:nil?)
        types = seeds.map do |seed|
          type = seed[:call].fetch("return_type")
          next unless /\A\(::[\w:]+(?: \| ::[\w:]+)+\)\z/.match?(type)
          type[1...-1].split(" | ").sort
        end
        next unless types.first && types.uniq.one? && seeds.map { _1[:call].except("return_type") }.uniq.one?
        {hit:,seeds:,index:,members:types.first}
      end
      next if edges.any?(&:nil?) || !edges.map { _1[:members] }.uniq.one?
      type = "("+edges.first[:members].join(" | ")+")"
      [key,{before:,after:before.sub("(untyped ","(#{type} "),edges:,
        assumes:"all private entries in direct app calls; stable dispatch, paired union contracts, no reflection or external callbacks"}]
    end.to_h
  end
end

# frozen_string_literal: true
require "json"
require "prism"
require "digest"

module ShortExits
  module_function

  def index(path)
    files = JSON.parse(File.read(path)).fetch("files")
    files.select { _1["kind"] == "ruby" && _1["status"] == "typed" }.to_h do |f|
      [f["path"],f["calls"].group_by { _1.values_at("method_name","start","end") }]
    end
  end

  def witness(node,path,indexes)
    loc = node.location
    key = [node.name.to_s,{"line"=>loc.start_line,"column"=>loc.start_character_column},
      {"line"=>loc.end_line,"column"=>loc.end_character_column}]
    calls = indexes.map do |idx|
      matches = idx.dig(path,key)
      return unless matches&.one?
      c = matches.first
      return unless c["kind"] == "typed" && c["method_decls"]&.any?
      c.slice("method_decls","return_type","receiver_type")
    end
    return unless calls.uniq.one?
    {key:,call:calls.first}
  end

  def derive(fn,path,owner,kind,indexes)
    return unless fn.body.body.one? && indexes.size == 2
    tail = fn.body.body.first
    return if tail.breadth_first_search { |n| %i[return_node break_node next_node rescue_modifier_node lambda_node yield_node].include?(n.type) }
    if Prism::AndNode === tail
      test = tail.left
      return unless Prism::CallNode === test && test.name == :is_a? && !test.block && !test.safe_navigation? &&
        Prism::LocalVariableReadNode === test.receiver && test.arguments&.arguments&.one? &&
        Prism::ConstantReadNode === test.arguments.arguments.first && test.arguments.arguments.first.name == :String
      rhs = tail.right
      return unless Prism::CallNode === rhs && !rhs.block && !rhs.safe_navigation?
      hit = witness(rhs,path,indexes)
      return unless hit && hit[:call]["return_type"] == "bool"
      methods = hit[:call]["method_decls"]
      if methods == ["::String##{rhs.name}"]
        return unless [:match?,:start_with?].include?(rhs.name) && Prism::LocalVariableReadNode === rhs.receiver &&
          rhs.receiver.name == test.receiver.name
      else
        return unless methods == ["::#{owner}::ActiveRecord_Relation#exists?"]
      end
      return {type:"bool",hit:,test:test.location.start_offset,
        assumes:"standard is_a? with lexical String, false short-circuit, stable checked predicate dispatch on truthy path"}
    end
    return unless Prism::CallNode === tail && !tail.safe_navigation? && !tail.block
    hit = witness(tail,path,indexes)
    return unless hit
    value = hit[:call]["return_type"]
    methods = hit[:call]["method_decls"]
    if kind == "singleton" && methods == ["::Array#freeze"] && value == "::Array[::#{owner}]" && !tail.arguments
      map = tail.receiver
      return unless Prism::CallNode === map && map.name == :map && !map.safe_navigation? && Prism::BlockNode === map.block &&
        Prism::StatementsNode === map.block.body && map.block.body.body.one?
      filter = map.receiver
      return unless Prism::CallNode === filter && filter.name == :filter_map && !filter.safe_navigation? && Prism::BlockNode === filter.block
      array = filter.receiver
      return unless Prism::CallNode === array && array.name == :Array && !array.receiver && !array.block
      ctor = map.block.body.body.first
      return unless Prism::CallNode === ctor && !ctor.receiver && ctor.name == :new && !ctor.block
      return {type:value,hit:,assumes:"standard map on Array and freeze; normal class constructor returns instance"}
    end
    nil
  end

  def tails(node)

    case node
    when Prism::AndNode,Prism::OrNode then tails(node.left)+tails(node.right)
    when Prism::CallNode then [node]
    else []
    end
  end
end
if $PROGRAM_NAME == __FILE__
  root,rows,delta,*paths = ARGV
  indexes = paths.map { ShortExits.index(_1) }
  done = JSON.parse(File.read(delta))["evidence"].map { _1["key"] }
  remaining = JSON.parse(File.read(rows)).select { _1["before"] == "unknown_return" && !done.include?(_1["key"]) }
  p remaining.map { _1["tail"] }.tally
  remaining.each do |entry|
    file = entry["file"]
    fn = Prism.parse_file("#{root}/#{file}").value.breadth_first_search { |n| Prism::DefNode === n && n.location.start_line == entry["line"] }
    next unless fn && Prism::StatementsNode === fn.body
    nodes = ShortExits.tails(fn.body.body.last)
    next if nodes.empty?
    hits = nodes.map { ShortExits.witness(_1,file,indexes)&.dig(:call,"return_type") }
    puts "#{entry["key"].join(".")} #{hits.inspect}" if hits.any? { _1 && _1 != "untyped" }
  end
end

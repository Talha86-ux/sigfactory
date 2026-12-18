# frozen_string_literal: true

# shop_slots.rb <run> [<base run>]: Derived's slots limited to the defs written
# in the copy's app/**/*.rb, keyed by the nesting Prism reads.
require "prism"; require "json"
require_relative "derived"
def defs(root)
  keys = []
  walk = lambda do |node, nest, single|
    case node
    when Prism::ClassNode, Prism::ModuleNode
      n = nest + [node.constant_path.slice]
      node.body && walk.(node.body, n, false)
    when Prism::SingletonClassNode
      node.body && walk.(node.body, nest, true)
    when Prism::DefNode
      keys << ["::" + nest.join("::"), single || !node.receiver.nil?, node.name.to_s]
    else
      node.compact_child_nodes.each { walk.(_1, nest, single) }
    end
  end
  Dir[File.join(root, "app/app/**/*.rb")].each { walk.(Prism.parse_file(_1).value, [], false) }
  keys
end
def count(run, keys)
  t = Derived.slots(JSON.parse(File.read("#{run}/facts.json")), JSON.parse(File.read("#{run}/results.json")))
  missing = keys.reject { t.key?(_1) }
  rows = keys.filter_map { t[_1] }
  r = rows.count { _1["result"] }
  ps = rows.sum { _1["params"].size }; pd = rows.sum { _1["params"].count { |_, v| v } }
  full = rows.count { _1["result"] && _1["params"].values.all? }
  part = rows.count { (_1["result"] || _1["params"].values.any?) } - full
  { defs: keys.size, found: rows.size, missing: missing, results: r, params: ps, params_derived: pd, full: full, partial: part, table: t }
end
keys = defs(ARGV[0])
a = count(ARGV[0], keys)
puts a.except(:table, :missing).inspect, "missing: #{a[:missing].inspect}"
if ARGV[1]
  b = count(ARGV[1], defs(ARGV[1]))
  puts b.except(:table, :missing).inspect
  keys.each { |k| x = a[:table][k]; y = b[:table][k]; puts "changed #{k.inspect}" if x && y && (x["result"] != y["result"] || x["params"] != y["params"]) }
end
if ENV["REASONS"]
  res = JSON.parse(File.read("#{ARGV[0]}/results.json"))["methods"].to_h { [[_1["owner"], _1["singleton"], _1["name"]], _1] }
  keys.each { |k| m = res[k]; puts "#{k.inspect}\t#{m ? (m["type"] || "untyped: " + m["reason"].to_s) : "no decision"}" }
end

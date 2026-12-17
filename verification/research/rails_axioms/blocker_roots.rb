# For each rename blocker "the receiver is untyped", the loss point of the
# untyped call at that place (as loss.rb), and for a local root the kind
# of origin from untyped_roots' rules (parameter, call, block). Counts
# distinct blocked methods per loss point.
require "json"
require_relative "../../metrics/untyped_roots"
calls = JSON.parse(File.read(ARGV[0])); checked = ARGV[2]
blockers = File.readlines(ARGV[1]).map { JSON.parse(_1) }.select { _1[3].include?("receiver is untyped") }
rng = ->(e) { [e.dig("start", "line"), e.dig("start", "column"), e.dig("end", "line"), e.dig("end", "column")] }
files = calls["files"].to_h { [_1["path"], _1["calls"] || []] }
UntypedRoots.index_returns(calls)
per = Hash.new { |h, k| h[k] = Hash.new(0) }
blockers.each do |target, path, line, _|
  name = target[/[#.]([^#.]+)\z/, 1]
  list = files[path] or (per["(file not checked)"][target] += 1; next)
  by = list.to_h { [rng.(_1), _1] }
  c = list.find { _1["kind"] == "untyped" && _1.dig("start", "line") == line && _1["method_name"] == name }
  unless c
    per["(no untyped call found)"][target] += 1
    next
  end
  key = nil
  (c["receiver_chain"] || []).reverse.each do |link|
    e = by[rng.(link)]
    if e.nil?
      next if link["type"] != "untyped"
      key = "root #{link["node"]}"
      break
    end
    next if e["return_type"] != "untyped" && e["kind"] == "typed"
    rt = e["receiver_type"].to_s
    key = rt.empty? || rt == "untyped" ? "root #{link["node"]}" : "lost at #{(e["method_decls"] || []).first || e["method_name"]}"
    break
  end
  key ||= "root #{c.dig("receiver", "node")}"
  per[key][target] += 1
end
per.sort_by { -_2.size }.first(30).each { |k, v| puts "#{v.size}\t#{k}" }

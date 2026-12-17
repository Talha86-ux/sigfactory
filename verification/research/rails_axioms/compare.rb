# Compares two scarp calls documents of the same app: call kinds, untyped
# calls, and diagnostics by place (path, line, code). Prints each new and
# each lost diagnostic.
require "json"
a, b = ARGV.first(2).map { JSON.parse(File.read(_1)) }
def stats(d)
  kinds = Hash.new(0); diags = Hash.new(0); typed_ret = 0
  d["files"].each do |f|
    (f["calls"] || []).each { kinds[_1["kind"]] += 1; typed_ret += 1 if _1["kind"] == "typed" && _1["return_type"] != "untyped" }
    (f["diagnostics"] || []).each { diags[[f["path"], _1.dig("range", "start", "line") || _1.dig("start", "line"), _1["code"] || _1["id"], _1["message"].to_s[0, 140]]] += 1 }
  end
  [kinds, diags, typed_ret]
end
ka, da, ta = stats(a); kb, db, tb = stats(b)
puts "kinds before #{ka.to_a.sort_by(&:to_s).to_h}"; puts "kinds after  #{kb.to_a.sort_by(&:to_s).to_h}"
puts "typed with a typed result: #{ta} -> #{tb}"
puts "diagnostics: #{da.values.sum} -> #{db.values.sum}"
(db.keys - da.keys).each { puts "+ #{_1.join(" ")}" }
(da.keys - db.keys).each { puts "- #{_1.join(" ")}" }

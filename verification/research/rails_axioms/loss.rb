# For each untyped call, the first call of its receiver chain whose
# receiver is typed and whose result is untyped: where a type was lost.
# A chain that starts at an untyped local, ivar or self call is counted
# by its root instead.
require "json"
data = JSON.parse(File.read(ARGV.fetch(0)))
rng = ->(e) { [e.dig("start", "line"), e.dig("start", "column"), e.dig("end", "line"), e.dig("end", "column")] }
loss = Hash.new { |h, k| h[k] = [] }
data["files"].each do |file|
  calls = file["calls"] || []
  by = calls.to_h { [rng.(_1), _1] }
  calls.each do |c|
    next unless c["kind"] == "untyped"
    chain = (c["receiver_chain"] || []).reverse
    key = nil
    chain.each do |link|
      entry = by[rng.(link)]
      if entry.nil?
        next if link["type"] != "untyped"
        key = "root #{link["node"]}"
        break
      end
      next if entry["return_type"] != "untyped" && entry["kind"] == "typed"
      rt = entry["receiver_type"].to_s
      if rt.empty? || rt == "untyped"
        key = "root #{link["node"]}"
      else
        decl = (entry["method_decls"] || []).first || "(#{entry["kind"]}) #{rt}##{entry["method_name"]}"
        decl = decl.gsub(/::[A-Z][\w:]*?::ActiveRecord_(Relation|Associations_CollectionProxy|AssociationRelation)/) { "::MODEL::ActiveRecord_#{$1}" }
        key = "#{entry["kind"]} #{decl}"
      end
      break
    end
    key ||= "root #{c.dig("receiver", "node")}"
    loss[key] << "#{file["path"]}:#{c.dig("start", "line")}"
  end
end
total = loss.values.sum(&:size)
puts "untyped calls: #{total}"
loss.sort_by { -_2.size }.first((ARGV[1] || 40).to_i).each { |k, v| puts "#{v.size}\t#{k}\t#{v.first}" }

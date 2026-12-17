# dispatch_edges.rb <calls.json> <checked>: lists the calls Rails dispatches to a
# job's perform or a mailer's action, with the argument types the checker saw.
require "json"
calls, root = ARGV
jobs = Dir["#{root}/app/jobs/**/*.rb"].map { File.read(_1)[/class\s+(\S+)\s*</, 1] }.compact
mailers = Dir["#{root}/app/mailers/**/*.rb"].map { File.read(_1)[/class\s+(\S+)\s*</, 1] }.compact
actions = Dir["#{root}/app/mailers/**/*.rb"].to_h { [File.read(_1)[/class\s+(\S+)\s*</, 1], File.read(_1).scan(/^\s*def\s+([a-z_]\w*[?!]?)/).flatten] }
const = ->(c) { c["receiver_type"].to_s[/\Asingleton\(::(.+)\)\z/, 1] || (c["receiver_chain"] || []).reverse.find { _1["node"] == "const" }&.dig("type")&.[](/singleton\(::(.+)\)/, 1) }
JSON.parse(File.read(calls))["files"].each do |f|
  (f["calls"] || []).each do |c|
    k = const.(c)
    next unless k
    m = c["method_name"]
    edge =
      if jobs.include?(k) && %w[perform_later perform_now].include?(m) then "#{k}#perform"
      elsif mailers.include?(k) && actions[k]&.include?(m) && c["receiver_type"] =~ /singleton/ then "#{k}##{m}"
      end
    next unless edge
    puts [edge, "#{f["path"]}:#{c.dig("start", "line")}", m, c["receiver_type"], (c["arguments"] || []).map { _1["type"] }.inspect, c["keywords"].transform_values { _1["type"] }.inspect].join("\t")
  end
end

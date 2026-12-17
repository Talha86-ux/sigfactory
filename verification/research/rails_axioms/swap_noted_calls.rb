# swap_noted_calls.rb <compiled> <calls.json of the app with the noted texts
# laid over the plain files>: rewrites compiled/calls.json so each noted
# text's calls are the ones of that run, under the noted text's path.
require "json"
folder, run = ARGV
manifest = JSON.parse(File.read(File.join(folder, "templates.json")))
noted = Array(manifest["noted"]).to_h { [_1.fetch("path"), _1.fetch("text")] }
fresh = JSON.parse(File.read(run)).fetch("files").to_h { [_1.fetch("path"), _1] }
path = File.join(folder, "calls.json")
doc = JSON.parse(File.read(path, encoding: "UTF-8"))
swapped = 0
doc["files"] = doc.fetch("files").map do |f|
  original = noted.key(f.fetch("path"))
  next f unless original && fresh[original]
  swapped += 1
  fresh[original].merge("path" => f.fetch("path"))
end
File.write(path, JSON.generate(doc))
warn "swapped #{swapped} of #{noted.size} noted texts"

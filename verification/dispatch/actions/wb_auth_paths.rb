require "json"
require "rbs"
require "digest"
require "fileutils"
root,full,base,out=ARGV
raise if File.exist?(out)
facts=JSON.parse(File.read(full+"/facts.json"))
boot=Digest::SHA256.file(full+"/facts.json").hexdigest
files=facts.dig("inputs","files")
ns=facts["namespaces"].to_h { [_1["name"],_1] }
raise unless ns.fetch("ApplicationController")["includes"].include?("Authentication")
pins={"authentication"=>"49b593a56cb1bfe69adce50c7d749aaac76cc687db4e57b05254ae8ac5161755",
 "authentication/token_lookup"=>"49126ec788f436f6dc1939bab2d4787e0eb0f5ed8d691296c018ba08e837d250"}
pins.each do |stem,sha|
  path="app/controllers/concerns/#{stem}.rb"
  raise unless files[path]==sha && Digest::SHA256.file(root+"/"+path).hexdigest==sha
end
# Registration is a possible entry, not a guarantee of execution or ordering.
callbacks=%w[require_authentication resume_authentication refuse_read_only_token_access require_admin_access]
entries=facts["controllers"].map do |c|
  [c["name"],c["actions"],c["callbacks"].select { callbacks.include?(_1["method"]) }]
end
hosts=ns.values.filter_map do |n|
  links=n["includes"] & %w[Authentication Authentication::TokenLookup]
  [n["name"],links,n["prepends"]] unless links.empty?
end
def contract(base,file,needle)
  lines=File.readlines(base+"/"+file+".rbs").select { _1.include?(needle) }
  raise needle unless lines.one?
  lines.first.strip
end
access=["fresh access cache",contract(base,"oauth/access_token","def self.unbound:"),
 contract(base,"oauth/access_token","def self.find_active_by_raw_token:")]
raise unless access[1].end_with?("::Oauth::AccessToken::ActiveRecord_Relation") && access[2].end_with?("(::Oauth::AccessToken | nil)")
forward=File.readlines(base+"/oauth/access_token.rbs").grep(/forwards_to: ::Oauth::AccessToken.find_active_by_raw_token}/)
raise unless forward.size==2 && forward.all? { _1.strip.end_with?("(::Oauth::AccessToken | nil)") }
access << forward.first.strip
api=["fresh api cache",contract(base,"api_token","def self.find_by_raw_token:")]
raise unless api.last.end_with?("::ApiToken?")
presence=["ActiveSupport present? boolean"]
plans={"authentication/token_lookup"=>{
 "bearer_token"=>["::String?",["String#[] single capture or nil"]],
 "find_access_token_by_header"=>["::Oauth::AccessToken?",access],
 "find_api_token_by_header"=>["::ApiToken?",api],
 "find_read_only_token_by_header"=>["(::Oauth::AccessToken | ::ApiToken | nil)",access+api+["truthy access token returned only on read_only?"]]
},"authentication"=>{
 "signed_in?"=>["bool",presence],
 "read_only_token?"=>["bool",presence],
 "read_request?"=>["bool",["standard request get? and head? boolean"]]
}}
changes={}
FileUtils.cp_r(base,out)
plans.each do |stem,rows|
  path=out+"/"+stem+".rbs"
  src=File.read(path)
  rows.each do |name,(type,deps)|
    next if deps.include?(ENV["REVOKE"]) || ENV["HOLD"].to_s.split(",").include?(name)
    prefix="def #{name}: () ?{ (?) -> untyped } -> "
    raise name unless src.lines.one? { _1.include?(prefix+"untyped") }
    src.sub!(prefix+"untyped",prefix+type)
    changes[name]=[stem,type,deps]
  end
  RBS::Parser.parse_signature(src)
  File.write(path,src)
end
File.write(out+".json",JSON.generate({boot:,entries:,hosts:,pins:,plans:,changes:,verified:false,rename:false,
 assumes:["stable included methods and core dispatch","each cache initially absent then only its own writes"],
 holds:["unknown helper or reflective entries","callback filters may skip; no unconditional state propagation"]}))
p [entries.size,entries.sum{_1.last.size},changes.keys]

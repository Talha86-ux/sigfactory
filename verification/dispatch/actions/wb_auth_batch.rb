# Offline research. Inputs: matching source tree, full artifact, new overlay path.
# No application boot. No product signature or rename use.
require "digest"
require "fileutils"
require "json"
require "rbconfig"
require "tmpdir"
require "rbs"
root,full,out=ARGV
raise if File.exist?(out) || File.exist?(out+".json")
boot=Digest::SHA256.file(full+"/facts.json").hexdigest
raise unless boot=="b54a88c7de84149beb1087a8c0f31ea1e5f32fbe6ec2c4aba025f780e4a23f0b"
base=full+"/sig/sigfactory"
path="app/models/api_token.rb"
sha=Digest::SHA256.file(root+"/"+path).hexdigest
raise unless sha=="b4c1825b4facd81d48c6e0d97b3907fb5126ea10e9e7d416522f6769924451f8"
raise unless JSON.parse(File.read(full+"/facts.json")).dig("inputs","files",path)==sha
Dir.mktmpdir do |tmp|
  a,b,c=%w[seed callbacks sessions].map { |s| File.join(tmp,s) }
  FileUtils.mkdir_p(a+"/oauth")
  %w[authentication.rbs authentication oauth/access_token.rbs api_token.rbs].each do |file|
    FileUtils.cp_r(base+"/"+file,a+"/"+file)
  end
  api=a+"/api_token.rbs"
  src=File.read(api)
  old="def self.find_by_raw_token: (untyped raw_token) ?{ (?) -> untyped } -> "
  raise unless src.lines.one? { _1.strip==old+"untyped" }
  src.sub!(old+"untyped",old+"::ApiToken?")
  RBS::Parser.parse_signature(src)
  File.write(api,src)
  # Internal premise only. Never emit a change to the model file.
  env={"HOLD"=>"find_access_token_by_header"}
  system(env,RbConfig.ruby,__dir__+"/wb_auth_paths.rb",root,full,a,b,exception:true)
  system(RbConfig.ruby,__dir__+"/wb_session_paths.rb",root,full,b,c,exception:true)
  data=[b,c].map { JSON.parse(File.read(_1+".json")) }
  raise unless data.all? { _1["boot"]==boot && !_1["verified"] && !_1["rename"] }
  FileUtils.mkdir_p(out+"/authentication")
  %w[authentication.rbs authentication/token_lookup.rbs].each { |f| FileUtils.cp(c+"/"+f,out+"/"+f) }
  File.write(out+".json",JSON.pretty_generate({boot:,sha:,data:,verified:false,rename:false,
    premise:"fresh api cache requires prefix guard and ordinary relation find_by on normal exit",
    withheld:"nullable access lookup requires correlation with admin predicate"}))
end

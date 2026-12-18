require "json"
require "digest"
require "rbs"
require "fileutils"
require "prism"
root,full,base,out=ARGV
raise if File.exist?(out)
boot=Digest::SHA256.file(full+"/facts.json").hexdigest
files=JSON.parse(File.read(full+"/facts.json")).dig("inputs","files")
pins={"app/controllers/concerns/authentication.rb"=>"49b593a56cb1bfe69adce50c7d749aaac76cc687db4e57b05254ae8ac5161755",
 "app/models/oauth/scoped.rb"=>"27308822b1faade4f9d91ae333a53496ef9cc4d5fd04e87111f072ecb38b1053",
 "app/controllers/sessions/transfers_controller.rb"=>"793c473b371a40f2df0c9490dcd58749c23d148ad6d6d62a64501c62e0aacf16",
 "app/controllers/sessions_controller.rb"=>"ac9147cad83b9ab74d60c7ceb06d692f6df315d7cd0a51a2acf46d43bde31bda",
 "app/controllers/first_runs_controller.rb"=>"5a044269c7840294e382478d4101b4f5fa48695c6ad924fc3fb5b3d29d8d7055",
 "app/controllers/users_controller.rb"=>"2e7b5ea90a604ea74fb213e6e0519f9a7679379f231b9db8c19e53c311d094be"}
pins.each { |p,h| raise p unless files[p]==h && Digest::SHA256.file(root+"/"+p).hexdigest==h }
start=["User.active.find_by_transfer_id truthy","authenticate_by truthy","FirstRun.create!","User.create!","User.sessions.start!"]
resume=["find_session_by_cookie truthy"]
plans={
 "set_authenticated_by"=>["::Symbol",nil,["three literal symbols"]],
 "request_full_access"=>["::String",nil,["FULL or ADMIN constant"]],
 "start_new_session_for"=>["::User","::Session",start],
 "resume_session"=>["::Session",nil,resume],
 "authenticated_as"=>["::Session",nil,start+resume],
 "set_authentication_cookie"=>["::Session",nil,start+resume]
}
sites=plans.keys.to_h { [_1,[]] }
files.each do |path,sha|
  next unless path.start_with?("app/") && path.end_with?(".rb")
  raise path unless Digest::SHA256.file(root+"/"+path).hexdigest==sha
  tree=Prism.parse_file(root+"/"+path)
  raise path unless tree.success?
  tree.value.breadth_first_search do |n|
    if Prism::CallNode===n && (calls=sites[n.name.to_s])
      calls << [path,n.location.start_line,n.slice]
      raise path unless pins.key?(path) && !n.receiver
    end
    false
  end
end
raise sites.inspect unless sites.transform_values(&:size).values==[3,3,4,1,2,1]
src=File.read(base+"/authentication.rbs")
changes=plans.reject { |_,(_,_,deps)| deps.include?(ENV["REVOKE"]) }
changes.each do |name,(input,result,_)|
  row=src.lines.select { _1.start_with?("  private def #{name}:") }
  raise name unless row.one? && row.first.match?(/:\s+\(\??untyped /)
  updated=row.first.sub("untyped",input)
  if result
    raise unless updated.sub!(/ -> untyped$/, " -> "+result)
  end
  src.sub!(row.first,updated)
end
RBS::Parser.parse_signature(src)
FileUtils.cp_r(base,out)
File.write(out+"/authentication.rbs",src)
File.write(out+".json",JSON.generate({boot:,pins:,sites:,changes:,verified:false,rename:false,
 assumes:["app direct private entries complete; no reflective or external invocation","stable Rails associations and callback dispatch","no competing writes to @user","ordinary tap"]}))
p changes.keys

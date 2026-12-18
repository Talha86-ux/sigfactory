# frozen_string_literal: true

# Run from the checkout root in its bundle:
#   bundle exec ruby verification/research/rails_axioms/shop_run.rb <checkout> <out dir>
# shop_run.rb <checkout> <out dir>: a booted copy of the shop with no
# signature file of its own and types from bodies on; runs facts and rbs
# from the checkout and keeps facts.json and results.json in out dir.
require "open3"
co, out = ARGV
$LOAD_PATH.unshift File.expand_path("test", Dir.pwd)
require "test_helper"
FileUtils.rm_rf(out); FileUtils.mkdir_p(out)
dir = File.join(out, "app"); FileUtils.mkdir_p(dir)
Shop.copy(dir, database: true)
Dir[File.join(dir, "sig/*.rbs")].each { FileUtils.rm(_1) }
FileUtils.rm_rf(File.join(dir, "sig/sigfactory"))
File.write(File.join(dir, "config/sigfactory.rb"), "\nSigfactory.types_from_bodies = true\n", mode: "a")
%w[facts rbs].each do |c|
  o, e, s = Open3.capture3(RbConfig.ruby, "-I", File.join(co, "lib"), File.join(co, "exe/sigfactory"), c, chdir: dir)
  File.write(File.join(out, "#{c}.log"), o + e)
  puts "#{c}: #{s.exitstatus}"
end
FileUtils.cp(File.join(dir, ".sigfactory/facts.json"), out)
FileUtils.cp(File.join(dir, ".sigfactory/results.json"), out) if File.exist?(File.join(dir, ".sigfactory/results.json"))

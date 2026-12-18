# frozen_string_literal: true
require_relative "yield_result"
require "rbs"

sample = <<~'SOURCE'
  def wrap(label)
    File.open(__FILE__) { |fd| yield handle: fd, name: label }
  end
SOURCE
derive = lambda do |src|
  tree = Prism.parse(src)
  raise src unless tree.success?
  YieldResult.derive(tree.value.statements.body.first)
end
sample = sample.sub("__FILE__", '"example"')
result = derive.call(sample)
raise unless result.fetch(:fields) == {"handle"=>"::File","name"=>"Input"}
RBS::Parser.parse_method_type(result.fetch(:signature))
['label ||= "x"', '(return 1 if label)', '*paths'].each do |expr|
  raise expr if derive.call(sample.sub('"example"',expr))
end
['|label| yield handle: label, name: label', '|fd| yield handle: fd, name: other',
 '|fd| yield handle: fd, name: label; nil'].each do |body|
  raise body if derive.call(sample.sub(/\|fd\| .* }/,body+" }"))
end
def wrap(label)
  File.open(__FILE__) { |fd| yield handle: fd, name: label }
end
raise unless wrap(1) { |record| record.fetch(:handle).is_a?(File) && record.fetch(:name) } == 1
raise unless wrap(nil) { |record| record[:name] }.nil?
raise unless wrap("input") { false } == false
begin
  wrap(1)
  raise "unexpected normal exit"
rescue LocalJumpError
end
puts "yield_result OK"

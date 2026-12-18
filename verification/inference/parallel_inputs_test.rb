# frozen_string_literal: true
require_relative "parallel_inputs"

def source(body)
  ast = Prism.parse("def example; #{body}; use(b); end")
  raise body unless ast.success?
  fn = ast.value.statements.body.first
  expr,index = ParallelInputs.origin(fn,fn.body.body.last,:b)
  [expr.slice,index] if expr
end

raise unless source("a,b = one,two") == ["two",1]
raise unless source("b = one") == ["one",0]
["a,b = one,*two","a,b = one","b = one; b ||= two","b = one if test","b,b = one,two","a,*b = one,two"].each do |body|
  raise body if source(body)
end
puts "parallel_inputs OK"

# frozen_string_literal: true
require "rbs"
require_relative "private_flow"
require_relative "parallel_inputs"

# Invented source and report coordinates. These are fixtures, not observations.
path = "app/example.rb"
source = <<~RUBY_SOURCE
  class Example
    def self.entry
      group = source()
      relay(group)
    end
    def self.relay(group)
      consume(group)
    end
    def self.consume(group)
      group.label
    end
    def parse
      a, b = first(), second()
      classify(b)
    end
    def classify(value)
      value
    end
  end
RUBY_SOURCE
base = Hash.new { |h,k| h[k] = [] }
RBS::Parser.parse_signature(<<~SIG).last.each do |decl|
  class ::Example
    def self.entry: () -> untyped
    private def self.relay: (untyped group) -> untyped
    private def self.consume: (untyped group) -> untyped
    def parse: () -> untyped
    private def classify: (untyped value) -> untyped
  end
  class ::Group
    def label: () -> ::String?
  end
SIG
  decl.members.each do |m|
    base[[decl.name.to_s.delete_prefix("::"),m.kind.to_s,m.name.to_s]] << m
  end
end
tree = Prism.parse(source)
raise unless tree.success?
nodes = [tree.value]
nodes.each { nodes.concat(_1.compact_child_nodes) }
rows = nodes.grep(Prism::DefNode).map do |fn|
  {file:path,line:fn.location.start_line,key:["Example",fn.receiver ? "singleton" : "instance",fn.name.to_s]}
end
reports = [false,true].map do |reverse|
  calls = nodes.grep(Prism::CallNode).to_h do |call|
    loc = call.location
    key = [call.name.to_s,{"line"=>loc.start_line,"column"=>loc.start_character_column},
      {"line"=>loc.end_line,"column"=>loc.end_character_column}]
    type = case call.name
           when :source then "::Group"
           when :second then reverse ? "(::B | ::A)" : "(::A | ::B)"
           else "untyped"
           end
    owner = %i[source relay consume].include?(call.name) ? "::Example." : "::Example#"
    [key,[{"method_decls"=>[owner+call.name.to_s],"kind"=>"typed","receiver_type"=>"self","return_type"=>type}]]
  end
  {path=>calls}
end
solve = lambda do |indexes|
  args = [rows,{path=>nodes},base,indexes]
  [PrivateFlow.solve(*args),ParallelInputs.solve(*args)]
end
single,parallel = solve.call(reports)
raise unless single.size == 2 && single.fetch(%w[Example singleton consume]).dig(:projection,:result) == "::String?"
raise unless parallel.fetch(%w[Example instance classify])[:after] == "((::A | ::B) value) -> untyped"
raise unless solve.call(reports.take(1)).all?(&:empty?)
reports.last.fetch(path).delete_if { |k,_| %w[source second].include?(k.first) }
raise unless solve.call(reports).all?(&:empty?)
puts "paired private propagation and withdrawal OK"

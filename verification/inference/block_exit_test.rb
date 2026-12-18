# frozen_string_literal: true
require "rbs"
require_relative "block_exit"

sig = <<~RBS
  class ::Items
    def each: () { (::Item) -> void } -> ::Array[::Item]
            | () -> ::Enumerator[::Item, ::Array[::Item]]
  end
RBS
key = ["Items","instance","each"]
base = {key=>RBS::Parser.parse_signature(sig).last.first.members}
derive = lambda do |body|
  tree = Prism.parse("def run(items); #{body}; end")
  raise body unless tree.success?
  BlockExit.project(tree.value.statements.body.first,:items,"::Items",base)
end
raise unless derive.call("items.each { |i| next false }")[:result] == "::Array[::Item]"
["items.each","items.each { break false }","items.each { return nil }",
 "items = unknown; items.each {}","items&.each {}","items.each(1) {}"].each do |body|
  raise body if derive.call(body)
end
base.clear
raise if derive.call("items.each {}")
puts "block_exit OK"

# frozen_string_literal: true
require_relative "private_flow"
require "rbs"
base = Hash.new { |h,k| h[k] = [] }
RBS::Parser.parse_signature(<<~RBS).last.each do |decl|
  class ::Store
    def save: () -> ::Record
  end
  class ::Record
    def owner: () -> ::User?
  end
RBS
  decl.members.each { |m| base[[decl.name.to_s.delete_prefix("::"),"instance",m.name.to_s]] << m }
end
project = lambda do |body|
  fn = Prism.parse("def run(store); #{body}; end").value.statements.body.first
  PrivateFlow.project(fn,:store,"::Store",base)
end
raise unless project.call("store.save")[:result] == "::Record"
raise unless project.call("store.save.owner")[:result] == "::User?"
%w[store.save.owner.name store.save&.owner other.save store.load].each { |expr| raise expr if project.call(expr) }
raise if project.call("store = other; store.save")
base.delete(["Record","instance","owner"])
raise if project.call("store.save.owner")
puts "private projection OK"

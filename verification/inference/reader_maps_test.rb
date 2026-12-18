# frozen_string_literal: true
require_relative "reader_maps"

source = <<~'SOURCE'
  class Example
    attr_reader :list
    def initialize(items)
      @list = Array(items).map { |item| clean(item) }
    end
    def clean(item)
      item.to_s.strip.downcase
    end
    def labels
      list.map { |item| "label: #{item}" }
    end
  end
SOURCE

infer = lambda do |src|
  tree = Prism.parse(src)
  raise src unless tree.success?
  ReaderMaps.infer(tree.value.statements.body.first)
end
raise unless infer.call(source).transform_values(&:first) == {clean:"::String",labels:"::Array[::String]"}
raise unless infer.call(source.sub("item.to_s","item")).empty?
raise unless infer.call(source.sub("attr_reader :list","attr_reader :list; def clear; @list = nil; end")).empty?
raise unless infer.call(source.sub("clean(item) }","break false }")).empty?
raise if infer.call(source.sub('list.map { |item|','list.map { |item| break nil;')).key?(:labels)
puts "reader maps OK"
raise if infer.call(source).key?(:list)
example = Class.new do
  attr_reader :list
  def initialize
    @list = ["entry"]
  end
  def labels
    list.map { |item| "label: #{item}" }
  end
end
object = example.new.freeze
object.list << 3
raise unless object.labels == ["label: entry","label: 3"]
puts "escaped reader held"

# frozen_string_literal: true

class ReceiptCaption
  attr_reader :prefix, :text, :ready

  def initialize(result)
    @prefix, @text, @ready = describe(result)
  end

  private

  def describe(result)
    result
  end
end

values = { "short" => ["a", "b"], "normal" => ["a", "b", true],
           "extra" => ["a", "b", true, 1], "wrong" => ["a", 2, false] }
seen = []
STDIN.each_line do |line|
  name, *expected = line.split
  seen << name
  object = ReceiptCaption.new(values.fetch(name))
  actual = [object.prefix, object.text, object.ready].map do |value|
    value == true || value == false ? "Bool" : value.class.name
  end
  raise "#{name}: #{actual} != #{expected}" unless actual == expected
end
raise unless seen.sort == values.keys.sort
puts "#{seen.size} tuple assignment cases matched CRuby"

# frozen_string_literal: true

# Check shared names and alternatives independently of Rails and the shop.
require "minitest/autorun"
require_relative "concerns"
require_relative "concern_certificates"

class ConcernTest < Minitest::Test
  def test_every_host_must_support_the_reader
    typed = { "type" => "TypedId::Type", "key" => "Customer::Id" }
    integer = { "type" => "ActiveRecord::ConnectionAdapters::SQLite3Adapter::SQLite3Integer" }
    a = { "attributes" => { "id" => typed, "email" => { "type" => "ActiveRecord::Type::Text" } } }
    b = { "attributes" => { "id" => integer } }
    assert_equal "::String?", Concerns.shared([a], ["email"]).fetch("email")
    assert_raises(KeyError) { Concerns.shared([a, b], ["email"]) }
    assert_raises(RuntimeError) { Concerns.shared([], ["id"]) }
    [a, b, b].permutation.each do |hosts|
      inferred = RBS::Parser.parse_type(Concerns.shared(hosts, ["id"]).fetch("id"))
      assert_equal [0, 1, 2], ConcernCertificates.tags(inferred).sort
    end
  end

  def test_no_unknown_return_arm
    assert_raises(KeyError) { ConcernCertificates.tags(RBS::Parser.parse_type("::String | untyped")) }
    assert_raises(RuntimeError) { Concerns.read("type" => "ArbitraryType") }
  end

  def test_endless_method_keeps_its_position
    input = "module Example\n  class_methods do\n    def label = name\n  end\nend\n"
    row = { "name" => "Example", "annotation" => 2 }
    output = Concerns.annotate(input, row)
    assert_equal input.lines.size, output.lines.size
    assert_equal input.lines[2], output.lines[2]
    assert_includes output, "do # @implements ::Example::ClassMethods"
    assert_raises(RuntimeError) { Concerns.annotate(input, row.merge("annotation" => 3)) }
  end
end

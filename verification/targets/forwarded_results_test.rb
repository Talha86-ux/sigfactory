# frozen_string_literal: true

# Check the evidence for a relation copy without loading a model. The
# method and its use must agree on a single owner, side and result.
require "minitest/autorun"
require "tmpdir"
require "hegel"
require_relative "own_results"
require_relative "forwarded_results"

class ForwardedResultsTest < Minitest::Test
  include Hegel::Syntax::Methods

  RELATION = "::Order::ActiveRecord_Relation"
  SHAPE = "() ?{ (?) -> untyped }"
  LINE = "  %a{forwards_to: ::Order.sorted} def sorted: #{SHAPE} -> untyped\n"

  def copies(result: RELATION, line: LINE, extra: "", body: 'order("id DESC")', receiver: RELATION, owner: "::Order")
    Dir.mktmpdir do |root|
      path = "app/order.rb"
      FileUtils.mkdir_p("#{root}/app")
      FileUtils.mkdir_p("#{root}/sig/sigfactory")
      File.write("#{root}/#{path}", "class Order\n  def self.sorted = #{body}\n  #{extra}\nend\n")
      File.write("#{root}/sig/sigfactory/order.rbs", "class #{RELATION} < ::ActiveRecord::Relation\n#{line}end\n")
      site = { "method_name" => "order", "receiver_type" => "self", "kind" => "typed",
               "self_type" => "singleton(::Order)", "return_type" => RELATION, "method_decls" => ["#{owner}.order"],
               "start" => { "line" => 2, "column" => 20 }, "end" => { "line" => 2, "column" => 20 + body.size } }
      use = { "method_name" => "sorted", "kind" => "typed", "receiver_type" => receiver, "method_decls" => ["#{RELATION}#sorted"] }
      document = { "files" => [{ "path" => path, "calls" => [site, use] }] }
      typed = result ? { "::Order.sorted" => ["  def self.sorted: #{SHAPE}", result] } : {}
      OwnResults::ForwardedResults.declarations(root, OwnResults::Source.new(root), typed, document)
    end
  end

  def test_a_gain_cannot_hide_a_lost_call_or_a_different_diagnostic
    calls = lambda do |kinds, message|
      rows = kinds.each_with_index.map { |kind, i| { "kind" => kind, "start" => i, "method_name" => "shop" } }
      { "files" => [{ "path" => "shop.rb", "calls" => rows, "diagnostics" => [{ "message" => message }] }] }
    end
    before = calls.call(%w[typed untyped untyped], "missing")
    check = OwnResults::ForwardedResults
    assert check.improves?(before, calls.call(%w[typed typed untyped], "missing"))
    refute check.improves?(before, calls.call(%w[untyped typed typed], "missing"))
    refute check.improves?(before, calls.call(%w[typed typed typed], "other"))
    refute check.improves?(before, calls.call(%w[typed typed], "missing"))
    refute check.improves?(before, before)
  end

  def test_only_a_concrete_result_on_the_marked_relation_is_copied
    assert_equal ["class #{RELATION}\n#{LINE.sub(/untyped\n\z/, "#{RELATION}\n")}end\n"], copies
    assert_empty copies(result: nil)
    assert_empty copies(line: LINE * 2)
    assert_empty copies(line: LINE.sub("::Order.sorted", "::Item.sorted"))
    assert_empty copies(line: LINE.sub(/%a\{.*?\} /, ""))
    assert_empty copies(line: LINE.sub("()", "(String)"))
    assert_empty copies(extra: "def self.sorted = nil")
    assert_empty copies(extra: "def self.order(x) = nil")
    assert_empty copies(body: 'order("id DESC") if open?')
    assert_empty copies(body: "order(value)")
  end

  def test_an_unrelated_declaration_or_receiver_cannot_supply_the_result
    Hegel.test(test_cases: 48, seed: 63) do |tc|
      result = tc.draw(sampled_from([RELATION, "self", "A", "untyped", "::Item::ActiveRecord_Relation"]))
      receiver = tc.draw(sampled_from([RELATION, "(#{RELATION} | nil)", "untyped"]))
      owner = tc.draw(sampled_from(["::Order", "::Item"]))
      allowed = owner == "::Order" && receiver == RELATION && result == RELATION
      assert_equal allowed, copies(result:, receiver:, owner:).one?
    end
  end
end

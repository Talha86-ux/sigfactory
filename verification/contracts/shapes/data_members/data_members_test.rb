# frozen_string_literal: true

# The same method name in a model and a Data class belongs to two
# different receivers. Check the boundary using a shop and its item.

require "minitest/autorun"
require "hegel"
require_relative "../../contract_case"
require_relative "../../../pipeline/chain"
require_relative "../constants/constants"
require_relative "data_members"

class DataMembersTest < Minitest::Test
  include Contracts::ContractCase
  include Hegel::Syntax::Methods

  SOURCE = <<~RUBY
    class Order
      Item = Data.define(:price, :tax) do
        def total = price + tax
        def discount = rate
      end
      def cost = price
    end
  RUBY

  def shop(source = SOURCE)
    files = { "app/models/order.rb" => source }
    base = "class ::Order\n  def cost: () -> untyped\n  def rate: () -> Integer\nend\n"
    text, constants = written("constants", text: base, report: { models: [{ owner: "Order" }] }, files:)
    report = { contracts: { constants: } }
    text, evidence = written("data_members", text:, files:, checked: files, report:)
    [text, evidence, files]
  end

  def test_readers_belong_to_the_item_alone
    text, report, files = shop
    assert report[:written], report.inspect
    annotated = Contracts.annotated(files, report.fetch(:annotations))
    errors = Pipeline::Chain.measure(annotated, text).fetch(:diagnostics).sort_by { _1[:line] }
    assert_equal [3, 4, 6], errors.map { _1[:line] }, errors.inspect
    assert_equal "Sigfactory::UntypedCall", errors.first[:id]
    assert_match(/::Order::Item.*rate/, errors[1][:message])
    assert_match(/::Order\x60.*price/, errors.last[:message])
    assert_equal 1, Contracts::DataMembers.probe(text, report)
  end

  def test_build_with_just_the_fields
    text, = shop
    calls = <<~RUBY
      Order::Item.new(10, 2).total
      Order::Item.new(tax: 2, price: 10).price
      Order::Item[10, 2].tax
      Order::Item[price: 10, tax: 2].total
      Order::Item.new(10)
      Order::Item.new(10, 2, 1)
      Order::Item.new(price: 10, tax: 2, total: 12)
    RUBY
    errors = Pipeline::Chain.measure({ "app/models/cart.rb" => calls }, text).fetch(:diagnostics)
    assert_equal [5, 6, 7], errors.map { _1[:line] }.uniq.sort, errors.inspect
  end

  def test_leave_uncertain_constants_alone
    [":price, :price", "price", "*fields", ":total", ":price, **options"].each do |args|
      refute shop(SOURCE.sub(":price, :tax", args))[1][:written]
    end
    refute shop(SOURCE.sub("do", "do # comment"))[1][:written]
    refute shop(SOURCE.sub("def total", "def self.total"))[1][:written]
    refute shop(SOURCE + "Order::Item = nil\n")[1][:written]
    refute shop("class Data; end\n" + SOURCE)[1][:written]
    refute shop(SOURCE.sub("class Order", "class Order\n  Data = Other"))[1][:written]
  end

  def test_only_distinct_members
    Hegel.test(test_cases: 30, database: nil) do |tc|
      a = tc.draw(integers(min_value: 0, max_value: 5))
      b = tc.draw(integers(min_value: 0, max_value: 5))
      source = SOURCE.sub(":price, :tax", ":field#{a}, :field#{b}")
      assert_equal a != b, !!shop(source)[1][:written]
    end
  end

  def test_certificate_needs_the_readers_and_the_owner
    text, report, = shop
    assert_certificate(
      no_constructor: [text.sub("self.new", "self.build")],
      missing_reader: [text.sub("def price: () -> untyped", "")],
      wrong_parent: [text.sub("::Data", "::Object")],
      no_note: [text, report.merge(annotations: [])]
    ) do |signature = text, evidence = report|
      certified("data_members", report: evidence, signatures: signature)
    end
  end
end

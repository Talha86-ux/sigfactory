# frozen_string_literal: true

require "test_helper"

# Which query calls sigfactory could not check, and what can be said for
# sure about why, on plain Steep with the stand-in for the Rails
# signatures.
class UncheckedTest < Minitest::Test
  RBS = <<~RBS
    class Probe
      @loose: untyped
      def initialize: (untyped customer) -> void
      def declared: (untyped order) -> untyped
      def reassigned: (untyped order) -> untyped
      def in_block: (Array[untyped] orders) -> untyped
      def loose: () -> untyped
      def via_loose: () -> untyped
      def missing: () -> untyped
      def chained: () -> untyped
      def typed: () -> untyped
      def on_untyped: () -> untyped
    end

    class Box
      def where: (untyped) -> untyped
    end
  RBS

  RUBY = <<~RUBY
    class Probe
      def initialize(customer)
        @customer = customer
      end

      def stored = @customer.orders.where(status: "paid")
      def kept = @loose.where(id: 1)
      def unsigned(order) = order.where(id: 1)
      def self.unsigned_class(scope) = scope.order(:placed_at)
      def declared(order) = order.where(id: 1)

      def reassigned(order)
        order = order.itself
        order.where(id: 1)
      end

      def in_block(orders) = orders.map { |order| order.pluck(:id) }
      def loose = nil
      def via_loose = loose.where(id: 1)
      def missing = nope.find_by(id: 1)

      def chained = @customer
        .orders
        .includes(:line_items)

      def typed
        Order.where(status: "paid").pluck(:id)
        Order.where.not(note: nil)
        @customer.orders.update(note: nil)
        Box.new.where(id: 1)
      end

      def on_untyped = @loose.each { |order| order.where(id: 1) }
    end
  RUBY

  def test_each_unchecked_call_says_what_its_receiver_is_when_that_is_sure
    report = Probe.unchecked(RUBY, rbs: RBS)
    assert_equal [
      "app/probe.rb:6:32: where is not checked: @customer.orders is untyped; Probe declares no type for @customer; " \
      "Coupon, Customer, and GiftCoupon answer orders",
      "app/probe.rb:7:20: where is not checked: @loose is untyped; @loose is an instance variable",
      "app/probe.rb:8:30: where is not checked: order is untyped; order is a parameter of Probe#unsigned, which has no signature",
      "app/probe.rb:9:41: order is not checked: scope is untyped; scope is a parameter of Probe.unsigned_class, which has no signature",
      "app/probe.rb:10:30: where is not checked: order is untyped; order is a parameter of Probe#declared",
      "app/probe.rb:14:10: where is not checked: order is untyped; order is a local variable",
      "app/probe.rb:17:52: pluck is not checked: order is untyped; order is a parameter of the block of Array#map, which yields it untyped",
      "app/probe.rb:19:24: where is not checked: loose is untyped; Probe#loose returns untyped",
      "app/probe.rb:20:21: find_by is not checked: nope is untyped; it is the result of a call to nope",
      "app/probe.rb:24:5: includes is not checked: @customer.orders is untyped; Probe declares no type for @customer; " \
      "Coupon, Customer, and GiftCoupon answer orders",
      "app/probe.rb:33:47: where is not checked: order is untyped; order is a parameter of the block of each, called on an untyped receiver"
    ], report.entries.map(&:to_s)
    assert_equal "checked 2 of 13 query calls", report.summary

  end

  def test_an_entry_carries_the_same_as_fields
    report = Probe.unchecked(RUBY, rbs: RBS)
    assert_equal({ path: "app/probe.rb", line: 9, column: 41, method: "order", receiver: "scope",
                   kind: "unsigned_parameter", name: "scope", owner: "Probe.unsigned_class", calls: ["order"] }, report.entries[3].to_h)
    assert_equal({ path: "app/probe.rb", line: 14, column: 10, method: "where", receiver: "order",
                   kind: "local_variable", name: "order" }, report.entries[5].to_h)
    assert_equal({ path: "app/probe.rb", line: 6, column: 32, method: "where", receiver: "@customer.orders",
                   kind: "undeclared_instance_variable", name: "@customer", owner: "Probe",
                   calls: ["orders"], models: %w[Coupon Customer GiftCoupon] }, report.entries[0].to_h)
  end

  HINTED = <<~RUBY
    class Probe
      def initialize(customer)
        @customer = customer
      end

      def heading(customer) = "\#{customer.email}: \#{customer.orders.where(status: "paid").count}"
      def lines(order) = [order.total, order.line_items.where(quantity: 1)]
      def saved(order) = order.save && order.line_items.where(quantity: 1)

      def latest(order)
        order = order.customer.last_order || order
        order.line_items.where(quantity: 1)
      end

      def picked
        order = loose
        [1].each { |order| order.line_items }
        order.line_items.where(quantity: 1)
      end

      def loose = nil
      def themed = @customer.theme

      private def paid = @customer.orders.where(status: "paid")
    end

    class Twice
      def initialize(customer)
        @customer = customer
      end

      def reset = @customer = nil
      def paid = @customer.orders.where(status: "paid")
    end
  RUBY

  # What the code calls on a variable that holds one value narrows down
  # which models it can be, and nothing is said of a variable bound twice.
  def test_an_entry_names_the_models_that_answer_what_is_called_on_its_variable
    assert_equal [
      "app/probe.rb:6:64: where is not checked: customer.orders is untyped; customer is a parameter of Probe#heading, which has no signature; " \
      "Customer is the only model that answers email and orders",
      "app/probe.rb:7:52: where is not checked: order.line_items is untyped; order is a parameter of Probe#lines, which has no signature; " \
      "LineItem and Order answer total and line_items",
      "app/probe.rb:8:52: where is not checked: order.line_items is untyped; order is a parameter of Probe#saved, which has no signature",
      "app/probe.rb:12:21: where is not checked: order.line_items is untyped; order is a local variable",
      "app/probe.rb:18:21: where is not checked: order.line_items is untyped; order is a local variable",
      "app/probe.rb:24:38: where is not checked: @customer.orders is untyped; Probe declares no type for @customer; " \
      "Customer is the only model that answers theme and orders",
      "app/probe.rb:33:30: where is not checked: @customer.orders is untyped; Twice declares no type for @customer"
    ], Probe.unchecked(HINTED, rbs: "class Probe\n  def loose: () -> untyped\nend\n\nclass Twice\nend\n").entries.map(&:to_s)
  end

  TESTED = <<~RUBY
    class ProbeTest < ActiveSupport::TestCase
      setup do
        @order = loose
      end

      test "an order lists its lines" do
        @order.total
        @order.line_items.where(quantity: 1)
      end
    end
  RUBY

  TESTED_RBS = <<~RBS
    class ActiveSupport::TestCase
      def self.test: (untyped name) ?{ () [self: instance] -> untyped } -> untyped
      def self.setup: (*untyped) ?{ () [self: instance] -> untyped } -> untyped
      def loose: () -> untyped
    end

    class ProbeTest < ActiveSupport::TestCase
    end
  RBS

  # Rails runs the blocks of test and setup on the test, so what they call
  # on an instance variable is what the test's methods call on it.
  def test_the_blocks_of_a_test_are_its_instance_methods
    assert_equal [
      "app/probe.rb:8:22: where is not checked: @order.line_items is untyped; ProbeTest declares no type for @order; " \
      "LineItem and Order answer total and line_items"
    ], Probe.unchecked(TESTED, rbs: TESTED_RBS).entries.map(&:to_s)
  end

  # A model answers what its facts give it, with the methods Rails defines
  # for each attribute and association, and what its superclasses and the
  # modules they include define.
  def test_a_model_answers_what_its_facts_give_it
    answering = ->(*names) { Sigfactory::Unchecked.answering(names, Shop.facts) }
    assert_equal %w[Customer], answering.("email", "orders")
    assert_equal %w[Coupon Customer GiftCoupon], answering.("orders")
    assert_equal %w[Coupon Customer GiftCoupon], answering.("label")
    assert_equal %w[Customer], answering.("theme", "comment_ids=", "reload_last_order")
    assert_equal %w[LineItem Order], answering.("remark_was", "coupon_changed?", "build_customer", "line_item_ids=", "shipped?", "gift_wrap", "summary")
    assert_equal %w[Comment Coupon Customer GiftCoupon LineItem Order Tracking::Scan Tracking::Shipment], answering.("id")
    assert_equal [], answering.("save")
    assert_equal [], answering.()
  end

  # Past three models, a list narrows nothing down, and a query a record
  # does not answer says the variable is a class or a relation.
  def test_a_list_of_models_is_left_out_when_it_says_nothing
    query = ->(calls) do
      origin = Sigfactory::Origin.new(kind: "parameter", name: "record", owner: "::Probe#run", declared: [], calls: calls)
      Sigfactory::Query.new(path: "app/probe.rb", line: 1, column: 0, method: "where", receiver: "untyped", text: "record.comments", origin: origin)
    end
    wide = Sigfactory::Unchecked.entry(query.(["id"]), Shop.facts)
    assert_equal [["id"], nil], [wide.calls, wide.models]
    relation = Sigfactory::Unchecked.entry(query.(%w[comments order]), Shop.facts)
    assert_equal [%w[comments order], nil], [relation.calls, relation.models]
    assert_equal %w[Customer], Sigfactory::Unchecked.entry(query.(%w[comments]), Shop.facts).models
  end

  def test_names_are_listed_as_a_sentence_lists_them
    assert_equal ["a", "a and b", "a, b, and c"], [%w[a], %w[a b], %w[a b c]].map { Sigfactory::Unchecked.listed(_1) }
  end
end

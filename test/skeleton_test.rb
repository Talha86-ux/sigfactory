# frozen_string_literal: true

require "test_helper"

# Plain Steep on the skeletons of the shop's own classes: the shape Ruby
# shows is held exactly and every type stays untyped, except what the app's
# own signature files declare, which keeps the app's type.
class SkeletonTest < Minitest::Test
  PROBE_RBS = <<~RBS
    class Probe
      def run: (Customer customer, Coupon coupon, Order order) -> untyped
    end
  RBS

  def check(body) = Probe.check("class Probe\n  def run(customer, coupon, order)\n#{body}  end\nend\n", rbs: PROBE_RBS).map(&:to_s)

  def test_calls_that_fit_the_shape_report_nothing
    assert_equal [], check(<<~RUBY)
      quote = ShippingQuote.new(Parcel.new(1), "courier", express: true)
      quote.carrier
      ShippingQuote.cheapest(Parcel.new(weight: 2)) { |found| found }
      Parcel.new(1, :abroad).heavy?
      Parcel[weight: 1, zone: :abroad].zone
      Address.new("1 High Street", "Leeds").street
      Address.new(street: "1 High Street", city: "Leeds").city
      Dimensions.new(1, 2).width = 3
      Dimensions.new(width: 1).height
      Dimensions.new
      Payments::CardCharge.new(order).amount
      customer.label
      Customer.label_prefix
      coupon.label
      Coupon.newest_first.where(code: "SPRING")
      order.annotate("left at the door", "aki", pinned: true)
    RUBY
  end

  def test_a_call_that_does_not_fit_the_shape_is_refused
    assert_equal [
      "app/probe.rb:3:14: [error] More positional arguments are required",
      "app/probe.rb:4:48: [error] Unexpected keyword argument",
      "app/probe.rb:5:0: [error] Cannot find compatible overloading of method `new` of type `singleton(::Parcel)`",
      "app/probe.rb:6:0: [error] Cannot find compatible overloading of method `new` of type `singleton(::Address)`",
      "app/probe.rb:7:33: [error] Type `::ShippingQuote` does not have method `rate`",
      "app/probe.rb:8:9: [error] Type `::Customer` does not have method `labels`",
      "app/probe.rb:9:7: [error] Type `singleton(::Coupon)` does not have method `label_prefixes`"
    ], check(<<~RUBY)
      ShippingQuote.new
      ShippingQuote.new(Parcel.new(1), express: true, fast: true)
      Parcel.new(1, :abroad, :fragile)
      Address.new(street: "1 High Street")
      ShippingQuote.new(Parcel.new(1)).rate(:domestic)
      customer.labels
      Coupon.label_prefixes
    RUBY
  end

  # Active Record hands a relation, an association relation, and an
  # association proxy any method the model answers and they do not define, such as a concern's class method.
  def test_a_relation_answers_the_models_own_class_methods
    assert_equal ["app/probe.rb:5:29: [error] Type `(::Coupon::ActiveRecord_Relation | ::Coupon::ActiveRecord_AssociationRelation)` does not have method `label_prefixes`"], check(<<~RUBY)
      Coupon.where(code: "SPRING").label_prefix
      Customer.where(name: "aki").label_prefix
      Coupon.where(code: "SPRING").label_prefixes
    RUBY
  end

  # The relation's copy runs the model's class method, so it is marked as
  # forwarding to the method whose def answers it, for a rename tool. The
  # mark holds only while the contract that says so stands in the app.
  def test_a_relations_copy_of_a_class_method_is_marked_as_forwarding_to_it
    rbs = File.read(File.join(Shop::DIR, "sig/sigfactory/coupon.rbs"))
    assert_includes rbs, "class ::Coupon::ActiveRecord_Relation"
    assert_equal 3, rbs.scan("%a{forwards_to: ::Labelled::ClassMethods#label_prefix} def label_prefix: ").size
    assert_equal 3, rbs.scan("%a{forwards_to: ::Coupon.issuing} def issuing: ").size
    assert_includes rbs, "  def issuing=: (untyped obj)", "a writer has no mark: RBS spells it, the rule of the mark does not"
    unshipped = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines, []).values.join
    refute_includes unshipped, "forwards_to"
  end

  def test_a_method_the_app_declares_keeps_the_apps_type
    assert_equal [
      "app/probe.rb:3:14: [error] Type `::String` does not have method `cents`",
      "app/probe.rb:4:54: [error] Type `::Integer` does not have method `upcase`",
      "app/probe.rb:5:45: [error] Cannot pass a value of type `::String` as an argument of type `::Symbol`"
    ], check(<<~RUBY)
      order.summary.cents
      ShippingQuote.new(Parcel.new(1)).price(zone: :abroad).upcase
      ShippingQuote.new(Parcel.new(1)).price(zone: "abroad")
    RUBY
  end
end

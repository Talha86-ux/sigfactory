# frozen_string_literal: true

require "test_helper"

# Plain Steep on the class methods Rails answers by forwarding them: each
# action of a mailer, which returns a delivery, and each public instance
# method of a CurrentAttributes class.
class ForwardedTest < Minitest::Test
  PROBE_RBS = <<~RBS
    class Probe
      def run: (Order order, Customer customer) -> untyped
    end
  RBS

  def check(body, collection: false)
    ruby = "class Probe\n  def run(order, customer)\n#{body}  end\nend\n"
    Probe.check(ruby, rbs: PROBE_RBS, collection: collection).map(&:to_s)
  end

  # The delivery hands what it does not define to the mail message. With
  # no collection the booted app gives the delivery and the message, so a
  # misspelled call on the delivery is seen either way.
  def test_a_mailer_answers_each_action_as_a_class_method_that_returns_a_delivery
    body = <<~RUBY
      ReceiptMailer.receipt(order, copy: true).deliver_later
      ReceiptMailer.receipt
      ReceiptMailer.reciept(order)
      ReceiptMailer.receipt(order).deliver_latr
      ReceiptMailer.receipt(order).subject
    RUBY
    action = [
      "app/probe.rb:4:14: [error] More positional arguments are required",
      "app/probe.rb:5:14: [error] Type `singleton(::ReceiptMailer)` does not have method `reciept`"
    ]
    action << "app/probe.rb:6:29: [error] Type `(::ActionMailer::MessageDelivery & ::Mail::Message)` does not have method `deliver_latr`"
    assert_equal action, check(body)
    assert_equal action, check(body, collection: true)
  end

  # with returns a mailer that runs each action through method_missing,
  # and the action returns a delivery that keeps the params. With no
  # collection the booted app gives that mailer and that delivery.
  def test_a_mailer_with_params_answers_each_action
    body = <<~RUBY
      ReceiptMailer.with(note: "gift").receipt(order, copy: true).deliver_later
      ReceiptMailer.with(note: "gift").receipt(order).subject
      ReceiptMailer.with(note: "gift").reciept(order)
    RUBY
    misspelled = ["app/probe.rb:5:33: [error] Type `(::ActionMailer::Parameterized::Mailer & ::ReceiptMailer::_Parameterized)` does not have method `reciept`"]
    assert_equal misspelled, check(body, collection: true)
    assert_equal misspelled, check(body)
  end

  def test_a_current_attributes_class_answers_its_instance_methods
    assert_equal [
      "app/probe.rb:5:8: [error] Type `singleton(::Current)` does not have method `custmer`"
    ], check(<<~RUBY)
      Current.customer = customer
      Current.customer_name
      Current.custmer
      Current.new.customer
    RUBY
  end
end

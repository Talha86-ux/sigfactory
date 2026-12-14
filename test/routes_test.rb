# frozen_string_literal: true

require "test_helper"

# Plain Steep on the route helpers of the shop: a class that includes the
# app's url helpers answers each route's _path and _url helper with a
# String, and nothing else answers them.
class RoutesTest < Minitest::Test
  PROBE_RBS = <<~RBS
    class Probe
      def run: (Order order, ReceiptLink link) -> untyped
    end
  RBS

  def check(body, collection: false, facts: Probe.shop(collection), app: Shop.app_signatures)
    ruby = "class Probe\n  def run(order, link)\n#{body}  end\nend\n"
    Probe.check(ruby, rbs: PROBE_RBS, facts: facts, app: app, collection: collection).map(&:to_s)
  end

  def test_a_class_with_the_url_helpers_answers_each_helper_with_a_string
    assert_equal [
      "app/probe.rb:4:23: [error] Type `::String` does not have method `cents`",
      "app/probe.rb:5:5: [error] Type `::ReceiptLink` does not have method `ordr_path`",
      "app/probe.rb:6:6: [error] Type `::Order` does not have method `order_path`"
    ], check(<<~RUBY)
      link.order_path(order).upcase + link.order_url(order, format: :pdf)
      link.order_path(id: 1).cents
      link.ordr_path(order)
      order.order_path(order)
    RUBY
  end

  # The module is what `url_helpers` returns in the Rails signatures.
  # With no collection that call returns untyped, so nothing is known of
  # the module and a misspelled helper on it is not seen.
  def test_the_module_of_url_helpers_answers_each_helper_itself
    body = <<~RUBY
      helpers = Rails.application.routes.url_helpers
      helpers.order_path(order).upcase + helpers.order_url(order)
      helpers.ordr_path(order)
    RUBY
    assert_equal ["app/probe.rb:5:8: [error] Type `singleton(::ActionDispatch::Routing::RouteSet::RouteSet_AnonymousModule)` does not have method `ordr_path`"],
                 check(body, collection: true)
    assert_empty check(body)
  end

  def test_a_mailer_has_only_the_url_helpers
    namespaces = Shop.facts.namespaces.map { _1.name == "ReceiptLink" ? _1.with(url_helpers: "urls") : _1 }
    assert_equal ["app/probe.rb:4:5: [error] Type `::ReceiptLink` does not have method `order_path`"],
      check(<<~RUBY, facts: Shop.facts.with(namespaces: namespaces))
        link.order_url(order)
        link.order_path(order)
      RUBY
  end

  def test_a_helper_the_app_declares_keeps_the_apps_type
    app = Shop.app_signatures.merge("sig/receipt_link.rbs" => "class ReceiptLink\n  def order_path: (Order order) -> String\nend\n")
    assert_equal ["app/probe.rb:3:16: [error] Cannot pass a value of type `::Integer` as an argument of type `::Order`"],
      check(<<~RUBY, app: app)
        link.order_path(1)
      RUBY
  end
end

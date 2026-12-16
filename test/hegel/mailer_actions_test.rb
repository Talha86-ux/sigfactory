# frozen_string_literal: true

# Check the link between a class call and its action. The rename tool
# decides whether a view or a translation still needs the old name.
require "test_helper"
require "hegel"
require "sigfactory/contracts"

class MailerActionsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def signature(facts)
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("actionmailer/mailer_actions: ") }
    Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, contracts).fetch(Sigfactory::Signatures.path_of("ReceiptMailer"))
  end

  def test_only_an_action_declared_here_carries_the_view_prefixes_in_order
    mailer = Shop.facts.namespaces.find { _1.name == "ReceiptMailer" }
    assert_equal ["receipt_mailer"], mailer.mailer_prefixes
    spaces = Shop.facts.namespaces.map { |s| s == mailer ? s.with(mailer_prefixes: %w[receipt_mailer shop/base]) : s }
    text = signature(Shop.facts.with(namespaces: spaces))
    assert_includes text, "%a{mailer_action: receipt_mailer shop/base} def self.receipt: (untyped order, ?copy: untyped)"
    assert_equal 1, text.scan("mailer_action:").size
    refute_includes text, "def self.store_name:"
  end

  def test_every_body_in_the_dispatch_is_needed
    assert_includes signature(Shop.facts), "%a{mailer_action: receipt_mailer}"
    keys = Sigfactory::Contracts.shipped.select { _1.name.start_with?("actionmailer/mailer_actions: ") }.flat_map(&:premises).map(&:key)
    assert_equal 7, keys.size
    Hegel.test(test_cases: 12, seed: 37) do |tc|
      key = tc.draw(sampled_from(keys))
      bodies = Shop.facts.bodies.map { |b| b.key == key ? b.with(state: "active", digest: "0" * 64) : b }
      refute_includes signature(Shop.facts.with(bodies: bodies)), "mailer_action:", key
    end
  end
end

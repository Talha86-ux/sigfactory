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
    contracts = Sigfactory::Contracts.shipped.select { _1.name.start_with?("actionmailer/mailer_actions: ") }
    keys = contracts.flat_map(&:premises).map(&:key)
    assert_equal 7, keys.size
    # Check every link in the signature once. Combinations only need
    # the dispatch decision, so they need no new signatures.
    keys.each do |key|
      bodies = Shop.facts.bodies.map { |b| b.key == key ? b.with(state: "active", digest: "0" * 64) : b }
      refute_includes signature(Shop.facts.with(bodies: bodies)), "mailer_action:", key
    end
    relevant = Shop.facts.bodies.select { keys.include?(_1.key) }
    Hegel.test(test_cases: 24, seed: 37) do |tc|
      changed = tc.draw(arrays(sampled_from(keys), max_size: keys.size, unique: true))
      bodies = relevant.map { |b| changed.include?(b.key) ? b.with(state: "active", digest: "0" * 64) : b }
      broken = Sigfactory::Contracts.standing(contracts, bodies).flat_map(&:broken)
      assert_equal changed.sort, broken.map { _1.premise.key }.sort
    end
  end
end

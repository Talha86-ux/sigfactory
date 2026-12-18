# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "sigfactory/contracts"

# The methods of a record that write its attributes or its row are typed
# by the contract that stands on their bodies, with the arguments of the
# registry's entry of the same name and the result the bodies give.
# Where the contract does not stand, or the entry gives another result,
# the method is untyped, with the reason.
class WithheldPersistenceTest < Minitest::Test
  PERSISTENCE = Sigfactory::Contracts.shipped.select { _1.name.start_with?("activerecord/record_persistence: ") }
  TOGGLE = "ActiveRecord::Persistence#toggle!@0"
  UNTYPED = "(*untyped, **untyped) ?{ (untyped) -> untyped } -> untyped\n"

  def text(facts, contracts = PERSISTENCE) = Sigfactory::Signatures.of(facts, Shop.declarations, Shop.outlines, contracts).fetch("order.rbs")

  def reasons(facts, contracts, name)
    Sigfactory::Signatures.untyped(facts, Shop.declarations, Shop.outlines, contracts)
                          .filter_map { |owner, entry| entry.reason if owner == "Order" && entry.subject == "method #{name}" }
  end

  def test_a_standing_contract_writes_the_registry_overloads
    text = text(Shop.facts)
    assert_match(/^  def toggle!: \(:id \| [^\n]*::String attribute\) -> bool\?\n/, text)
    assert_match(/^  def increment: \([^\n]*::String attribute, \?untyped by\) -> ::Order\n/, text)
    assert_match(/^  def update!: \(\?id: [^\n]*\) -> true\?\n/, text)
  end

  def test_another_body_leaves_toggle_untyped_and_says_why
    changed = Shop.facts.with(bodies: Shop.facts.bodies.map { _1.key == TOGGLE ? _1.with(digest: "0" * 64) : _1 })
    assert_includes text(changed), "  def toggle!: #{UNTYPED}"
    assert_equal 1, reasons(changed, PERSISTENCE, "toggle!").size
    assert_match(/^  def toggle: \([^\n]*\) -> ::Order\n/, text(changed))
  end

  # A contract whose result is not the one the registry's entry gives
  # leaves the method untyped: the arguments were built for another
  # result.
  def test_a_result_the_registry_does_not_give_leaves_the_method_untyped
    contracts = PERSISTENCE.map do |contract|
      contract.with(typed: contract.typed.map { _1.registry == "toggle" ? _1.with(type: "(?) -> bool") : _1 })
    end
    assert_includes text(Shop.facts, contracts), "  def toggle: #{UNTYPED}"
    assert_equal ["sigfactory has a type for it, and the registry's toggle gives ::Order, and the bodies the contract read give bool, so it stays untyped"],
                 reasons(Shop.facts, contracts, "toggle")
  end

  # A model that answers save with a def of its own, which gives a Symbol,
  # takes away the type of save, and with it the types of update and
  # toggle!, which give what save gives. update!, which saves with save!,
  # and toggle, which does not save, keep theirs.
  def test_a_model_that_overrides_save_withholds_save_and_what_gives_its_result
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      model = File.join(dir, "app/models/order.rb")
      text = File.read(model)
      File.write(model, text.sub("class Order < ApplicationRecord\n", "class Order < ApplicationRecord\n  def save(**) = super && :saved\n\n"))
      # The copy holds the committed facts, which the change of a model
      # makes old: read the app again.
      assert_equal 0, Shop.sigfactory(dir, "facts").first
      assert_equal 0, Shop.sigfactory(dir, "rbs").first
      order = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
      %w[update toggle!].each { assert_includes order, "  def #{_1}: #{UNTYPED}" }
      assert_match(/^  def update!: \(\?id: [^\n]*\) -> true\?\n/, order)
      assert_match(/^  def toggle: \([^\n]*\) -> ::Order\n/, order)
      assert_includes File.read(File.join(dir, "sig/sigfactory/customer.rbs")), "  def save: (**untyped) ?{ (untyped) -> untyped } -> bool?\n"
      _, out, = Shop.sigfactory(dir, "untyped")
      lines = out.lines.grep(/\AOrder method (?:save|update|toggle!):/)
      assert_match(/\AOrder method save: sigfactory has a type for it, and here /, lines.grep(/method save:/).first)
      %w[update toggle!].each do |name|
        assert_includes lines, "Order method #{name}: its type reads through `Order#save`, which stays untyped here, so it does not hold either\n"
      end
    end
  end

  # Without the contract, the registry writes the methods as before.
  def test_with_no_contract_the_registry_types_toggle
    assert_match(/^  def toggle!: \(:id \| [^\n]*::String attribute\) -> bool\?\n/, text(Shop.facts, []))
  end
end

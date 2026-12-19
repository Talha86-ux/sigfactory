# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# What a collection's writers give back, as the booted shop runs them,
# against what the signatures say they give. Each value the shop prints
# must be one the written type holds.
class ProxyReturnsTest < Minitest::Test
  PROBE = <<~RUBY
    shape = ->(value) { value.is_a?(Array) ? "Array[\#{value.map(&:class).uniq.join(",")}]" : value.class.to_s }
    customer = Customer.create!(name: "a")
    order = customer.orders.create!(total: 1)
    puts "replace array: \#{shape.(customer.orders.replace([order]))}"
    puts "replace proxy: \#{shape.(customer.orders.replace(customer.orders))}"
    puts "ids writer: \#{shape.(customer.reload.public_send(:order_ids=, [order.id]))}"
  RUBY

  # The lines that declare name, with the overloads that follow them.
  def declared(text, name)
    lines = text.lines.map(&:chomp)
    start = lines.index { _1.start_with?("  def #{name}: ") } or return []
    [lines[start], *lines[(start + 1)..].take_while { _1.match?(/\A +\| /) }]
  end

  def test_replace_and_the_ids_writer_give_the_records_the_shop_gives
    files = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)
    assert_equal ["  def replace: (::Array[::Order]) -> ::Array[::Order]?",
                  "             | (::Order::ActiveRecord_Associations_CollectionProxy) -> (::Array[::Order] | ::Order::ActiveRecord_Associations_CollectionProxy)?"],
                 declared(files.fetch("order.rbs"), "replace")
    assert_equal ["  def order_ids=: (::Array[(::Order::Id | ::Integer | ::String)]) -> ::Array[::Order]?"], declared(files.fetch("customer.rbs"), "order_ids=")
    assert_equal ["  def orders=: (::Order::ActiveRecord_Associations_CollectionProxy | ::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation | ::Array[::Order]) -> (::Order::ActiveRecord_Associations_CollectionProxy | ::Order::ActiveRecord_Relation | ::Order::ActiveRecord_AssociationRelation | ::Array[::Order])?"],
                 declared(files.fetch("customer.rbs"), "orders=")

    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "runner", PROBE, chdir: dir, unsetenv_others: true)
      assert status.success?, output
      assert_equal ["replace array: Array[Order]", "replace proxy: Order::ActiveRecord_Associations_CollectionProxy", "ids writer: Array[Order]"],
                   output.lines.map(&:chomp).grep(/\A(replace|ids)/)
    end
  end
  NIL_PROBE = <<~RUBY
    customer = Customer.create!(name: "a")
    order = customer.orders.create!(total: 1)
    unsaved = Order.new(total: 2)
    unsaved.define_singleton_method(:valid?) { |*| false }
    puts "delete none: \#{customer.orders.delete.inspect}"
    puts "destroy none: \#{customer.orders.destroy.inspect}"
    puts "delete one: \#{customer.orders.delete(order).map { _1.class.name }.inspect}"
    puts "push unsaved: \#{(customer.orders << unsaved).inspect}"
    puts "push new owner: \#{(Customer.new(name: "b").orders << Order.new).class}"
  RUBY

  # delete and destroy with no record, and a record that a saved owner
  # cannot save, give nil.
  def test_delete_destroy_and_push_can_give_nil
    files = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)
    order = files.fetch("order.rbs")
    assert_equal ["  def delete: (*(::Order | (::Order::Id | ::Integer | ::String))) -> ::Array[::Order]?"], declared(order, "delete")
    assert_equal ["  def destroy: (*(::Order | (::Order::Id | ::Integer | ::String))) -> ::Array[::Order]?"], declared(order, "destroy")
    ["`<<`", "push", "concat"].each do |name|
      assert_equal ["  def #{name}: (*(::Order | ::Array[::Order])) -> self?"], declared(order, name)
    end

    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "runner", NIL_PROBE, chdir: dir, unsetenv_others: true)
      assert status.success?, output
      assert_equal ["delete none: nil", "destroy none: nil", "delete one: [\"Order\"]", "push unsaved: nil",
                    "push new owner: Order::ActiveRecord_Associations_CollectionProxy"],
                   output.lines.map(&:chomp).grep(/\A(delete|destroy|push)/)
    end
  end

  # Each call moves a record that the customer does not hold yet, since a
  # replace that changes nothing commits nothing.
  ROLLBACK_PROBE = <<~RUBY
    customer = Customer.create!(name: "a")
    customer.orders.create!(total: 1)
    other = Customer.create!(name: "b")
    order = other.orders.create!(total: 2)
    Order.before_commit { raise ActiveRecord::Rollback if $rollback }
    $rollback = true
    puts "rollback replace array: \#{customer.orders.replace([order]).inspect}"
    puts "rollback replace proxy: \#{customer.reload.orders.replace(other.orders).inspect}"
    puts "rollback ids writer: \#{customer.reload.public_send(:order_ids=, [order.id]).inspect}"
    puts "rollback writer: \#{customer.reload.public_send(:orders=, [order]).inspect}"
  RUBY

  # A callback that rolls back the transaction of replace, the ids writer,
  # or the association's writer makes it give nil.
  def test_a_rolled_back_replace_gives_nil
    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "runner", ROLLBACK_PROBE, chdir: dir, unsetenv_others: true)
      assert status.success?, output
      assert_equal ["rollback replace array: nil", "rollback replace proxy: nil", "rollback ids writer: nil", "rollback writer: nil"],
                   output.lines.map(&:chomp).grep(/\Arollback/)
    end
  end
end

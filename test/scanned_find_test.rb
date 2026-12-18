# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# A loaded collection whose association names inverse_of finds by a scan
# of its records, and one id in an Array that no record has gives [nil].
# The shop's orders name their line items' inverse.
class ScannedFindTest < Minitest::Test
  PROBE = <<~RUBY
    order = Customer.create!(name: "a").orders.create!(total: 1)
    item = order.line_items.create!(sku: "a", unit_price: 1)
    order.line_items.load
    puts "found: \#{order.line_items.find([item.id]).map { _1&.class&.name }.inspect}"
    puts "missing: \#{order.line_items.find([item.id + 100]).inspect}"
    begin
      Order.find(order.id).line_items.find([item.id + 100])
    rescue ActiveRecord::RecordNotFound
      puts "unloaded: raises"
    end
  RUBY

  def find(text) = text.lines.map(&:chomp).each_cons(3).find { _1.first.start_with?("  def find: ") }

  def test_a_scanned_find_by_an_array_reads_nil_for_an_id_it_does_not_hold
    assert Shop.facts.model("Order").associations.find { _1.name == "line_items" }.inverse_of
    files = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines)
    proxy = files.fetch("line_item.rbs").split("class ::LineItem::ActiveRecord_Associations_CollectionProxy").last
    assert_equal "          | (::Array[::Integer] ids) -> ::Array[::LineItem?]", find(proxy)[1]
    # The model and its relation look up by the database, which raises for
    # an id it does not find, and a proxy no association scans does too.
    relation = files.fetch("line_item.rbs").split("class ::LineItem::ActiveRecord_Relation").last
    assert_equal "          | (::Array[::Integer] ids) -> ::Array[::LineItem]", find(relation)[1]
    orders = files.fetch("order.rbs").split("class ::Order::ActiveRecord_Associations_CollectionProxy").last
    assert_match(/\| \(::Array\[[^\n]*\] ids\) -> ::Array\[::Order\]\z/, find(orders)[1])

    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "runner", PROBE, chdir: dir, unsetenv_others: true)
      assert status.success?, output
      assert_equal ["found: [\"LineItem\"]", "missing: [nil]", "unloaded: raises"], output.lines.map(&:chomp).grep(/\A(found|missing|unloaded):/)
    end
  end
end

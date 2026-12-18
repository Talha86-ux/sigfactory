# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# An enum's column reads nil where the database holds a value the enum
# does not name, though the column holds no nil, and so does pluck.
class EnumReadsTest < Minitest::Test
  PROBE = <<~RUBY
    order = Customer.create!(name: "a").orders.create!(total: 1)
    Order.where(id: order.id).update_all(status: "lost")
    puts "reader: \#{Order.find(order.id).status.inspect}"
    puts "pluck: \#{Order.where(id: order.id).pluck(:status).inspect}"
  RUBY

  def test_an_enum_on_a_column_with_no_nil_reads_nil_for_a_value_it_does_not_name
    text = Sigfactory::Signatures.of(Shop.facts, Shop.declarations, Shop.outlines).fetch("order.rbs")
    assert_equal ['  %a{pure} def status: () -> ("pending" | "paid" | "shipped")?'], text.lines.map(&:chomp).grep(/def status: /)
    assert_includes text, '(:status column) -> ::Array[("pending" | "paid" | "shipped")?]'
    refute_includes text, '(:status column) -> ::Array["pending" | "paid" | "shipped"]'
    # A write still takes only the values the enum names.
    assert_includes text, '  def status=: (("pending" | "paid" | "shipped" | :pending | :paid | :shipped)) -> ("pending" | "paid" | "shipped" | :pending | :paid | :shipped)'

    Shop.require!(self)
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "runner", PROBE, chdir: dir, unsetenv_others: true)
      assert status.success?, output
      assert_equal ["reader: nil", "pluck: [nil]"], output.lines.map(&:chomp).grep(/\A(reader|pluck):/)
    end
  end
end

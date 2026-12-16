# frozen_string_literal: true

# Only a delegate that survived boot can identify a proxy method. An
# identical source line or a restored macro owner cannot prove that.
require "test_helper"
require "hegel"

class DelegateEvidenceTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_only_a_live_delegate_marks_the_proxy
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.open(File.join(dir, "config/sigfactory.rb"), "a") { _1.puts "\nSigfactory.trace_delegates = true" }
      File.open(File.join(dir, "app/models/line_item.rb"), "a") do |file|
        file.puts <<~RUBY
          class LineItem
            def self.billed = 10
            def self.sent = all
            def self.wrapped = all
            def self.sorted = all
          end
        RUBY
      end
      File.open(File.join(dir, "app/models/order.rb"), "a") do |file|
        file.puts <<~RUBY
          class Order
            delegate :billed, to: :line_items
            delegate :sent, to: :line_items, prefix: true
            delegate :wrapped, to: :line_items; define_method(:wrapped) { 30 }
            def self.delegate(*names, to:) = define_method(names.first) { 20 }
            delegate :sorted, to: :line_items
            singleton_class.remove_method(:delegate)
          end
        RUBY
      end
      status, out, err = Shop.sigfactory(dir, "rbs")
      assert_equal 0, status, [out, err].join
      facts = Sigfactory::Facts.load(File.join(dir, ".sigfactory/facts.json"))
      assert_equal({ "Order#billed" => "line_items#billed", "Order#line_items_sent" => "line_items#sent" }, facts.delegate_links)
      text = File.read(File.join(dir, "sig/sigfactory/order.rbs"))
      marks = text.lines.grep(/delegates_to:/)
      assert_equal 2, marks.size
      assert_includes text, "%a{delegates_to: ::LineItem::ActiveRecord_Associations_CollectionProxy#billed} def billed:"
      assert_includes text, "%a{delegates_to: ::LineItem::ActiveRecord_Associations_CollectionProxy#sent} def line_items_sent:"
      assert_empty Shop.facts.delegate_links

      # Exercise the shop after both model files have finished loading.
      run = "Rails.application.eager_load!; sample = Order.new; p [sample.billed, sample.sorted, sample.wrapped]"
      output, status = Open3.capture2e(Shop::UNBUNDLED, RbConfig.ruby, "bin/rails", "runner", run, chdir: dir, unsetenv_others: true)
      assert status.success?, output
      assert_includes output, "[10, 20, 30]"

      contracts = Sigfactory::Contracts.shipped.select { _1.forwards.include?("Module#delegate") }
      keys = contracts.flat_map(&:premises).map(&:key)
      method = Sigfactory::Facts::Method.new(name: "billed", singleton: false, visibility: "public", parameters: [])
      writer = ->(data) { Sigfactory::Signatures::Writer.new(data, Shop.declarations, [], contracts) }
      assert_includes writer.call(facts).delegate_link("Order", method), "delegates_to:"
      assert_empty writer.call(facts.with(delegate_links: {})).delegate_link("Order", method)
      # An extension can answer a proxy call before the model does.
      order = facts.model("Order")
      reader = order.associations.find { _1.name == "line_items" }
      other = reader.with(extensions: ["OrderListing"])
      [[], [reader, reader], [other], [reader.with(model: nil)]].each do |associations|
        models = facts.models.map { _1 == order ? order.with(associations: associations) : _1 }
        assert_empty writer.call(facts.with(models: models)).delegate_link("Order", method)
      end
      Hegel.test(test_cases: 8, seed: 23) do |tc|
        key = tc.draw(sampled_from(keys))
        changed = facts.bodies.map { _1.key == key ? _1.with(digest: "0" * 64) : _1 }
        assert_empty writer.call(facts.with(bodies: changed)).delegate_link("Order", method)
      end
    end
  end
end

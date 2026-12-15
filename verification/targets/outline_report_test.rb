# frozen_string_literal: true

# Compare an invented shop's source and signatures in separate folders.
# The raise catches a reader that starts loading the shop.
require "minitest/autorun"
require "tmpdir"
require "hegel"
require_relative "outline_report"

class OutlineReportTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_only_keyword_names_change_the_shape
    Hegel.test(test_cases: 30, database: nil) do |tc|
      name = tc.draw(sampled_from(%w[price tax count]))
      count = tc.draw(sampled_from((0..8).to_a))
      args = [["req", name]] * count
      shape = OutlineReport.shape(args + [["key", name], ["key", "item"]])
      assert_equal shape, OutlineReport.shape([["req", "other"]] * count + [["key", "item"], ["key", name]])
      refute_equal shape, OutlineReport.shape(args + [["key", "other"], ["key", "item"]])
    end
  end

  def test_comparison
    Dir.mktmpdir do |root|
      Dir.mkdir("#{root}/lib")
      Dir.mkdir("#{root}/sig")
      Dir.mkdir("#{root}/sig/generated")
      File.write("#{root}/lib/shop.rb", <<~SOURCE)
        raise "do not load"
        module Shop
          Item = Data.define(:name)
          Order = Struct.new(:price)
          def self.buy(id, tax: 0, &block) = id
          def self.extra = 0
          class Cart
            def add(item) = item
            def size = 0
          end
        end
      SOURCE
      File.write("#{root}/sig/generated/shop.rbs", <<~SIGNATURE)
        module Shop
          class Item < Data
            attr_reader name: String
          end
          class Order < Struct
            attr_accessor price: Integer
          end
          def self.buy: (Integer, ?tax: Integer) { () -> void } -> Array[String]
          class Cart
            def add: (item: untyped) -> String?
            def size: () -> Integer
          end
        end
      SIGNATURE
      File.write("#{root}/sig/shop.rbs", "class Shop::Stock\nend\n")
      report = OutlineReport.new.read(root)
      assert_equal({ "same" => 4, "missed" => 1 }, report[:totals]["namespace"])
      assert_equal({ "same" => 2, "missed" => 3, "different" => 1, "extra" => 1 }, report[:totals]["method"])
      assert_equal({ "Data.define" => 1, "Struct.new" => 2, "other" => 1 }, report[:misses])
      assert_equal({ "class" => 4, "nil union" => 1, "container" => 1 }, report[:types][:results])
      assert_equal({ "class" => 3, "block" => 1, "untyped" => 1 }, report[:types][:parameters])
    end
  end
end

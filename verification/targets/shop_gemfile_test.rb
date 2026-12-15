# frozen_string_literal: true

# Check the borrowed bundle without installing a gem or booting an app.
require "bundler"
require "fileutils"
require "minitest/autorun"
require "tmpdir"

class ShopGemfileTest < Minitest::Test
  def test_shop_can_load_the_locked_gems_without_starting_an_engine
    Dir.mktmpdir do |dir|
      file = File.join(dir, "Gemfile")
      FileUtils.cp(File.join(__dir__, "shop.gemfile"), file)
      File.write(File.join(dir, "target.rb"), <<~GEMS)
        source "https://rubygems.org"
        gem "shop_engine", "1.2.3"
        gem "shop_driver", require: false
      GEMS
      dsl = Bundler::Dsl.new
      dsl.eval_gemfile(file)
      engine, driver = dsl.dependencies
      assert_equal "shop_engine", engine.name
      assert_equal "= 1.2.3", engine.requirement.to_s
      assert_equal [:target], engine.groups
      assert_equal [], driver.autorequire
    end
  end
end

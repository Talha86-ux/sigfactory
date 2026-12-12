# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "railscan/reflect"

# What Reflect decides from where a class is defined, without a booted app.
class ReflectTest < Minitest::Test
  # A model in lib/ that extends a library's namespace is the app's; one
  # under vendor/ is a gem's.
  def test_a_model_anywhere_under_the_root_but_vendor_is_the_apps
    Dir.mktmpdir do |dir|
      root = File.realpath(dir)
      { "lib/rails_ext" => "ReflectTestLibModel", "vendor/gems/kit" => "ReflectTestVendorModel" }.each do |folder, name|
        FileUtils.mkdir_p(File.join(root, folder))
        path = File.join(root, folder, "model.rb")
        File.write(path, "class #{name}; end\n")
        load path
      end
      assert Railscan::Reflect.own?(ReflectTestLibModel, root)
      refute Railscan::Reflect.own?(ReflectTestVendorModel, root)
    ensure
      Object.send(:remove_const, :ReflectTestLibModel) if defined?(ReflectTestLibModel)
      Object.send(:remove_const, :ReflectTestVendorModel) if defined?(ReflectTestVendorModel)
    end
  end
end

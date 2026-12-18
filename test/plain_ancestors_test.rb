# frozen_string_literal: true

require "test_helper"

class PlainAncestorsTest < Minitest::Test
  def test_an_object_mixin_has_no_implicit_object_ancestor
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        module Inner
          def label = "x"
        end
        module Extension
          include Inner
        end
        class Object
          include Extension
        end
        module Separate
          include Inner
          def copied = label
        end
        class Sample
          def ordinary = "typed"
        end
      APP
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      %w[inner extension].each do |file|
        assert_includes File.read(File.join(root, "sig/sigfactory/#{file}.rbs")), ": ::BasicObject"
      end
      separate = File.read(File.join(root, "sig/sigfactory/separate.rbs"))
      assert_includes separate, "include ::Inner"
      refute_includes separate, ": ::BasicObject"
      assert_match(/def ordinary: .* -> ::String$/, File.read(File.join(root, "sig/sigfactory/sample.rbs")))
    end
  end
end

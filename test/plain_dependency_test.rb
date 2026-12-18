# frozen_string_literal: true

require "test_helper"

class PlainDependencyTest < Minitest::Test
  def test_a_reopened_class_keeps_the_dependency_constant
    Dir.mktmpdir do |root|
      %w[lib vendor/types config].each { FileUtils.mkdir_p(File.join(root, _1)) }
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      File.write(File.join(root, "Steepfile"), <<~STEEP)
        target :lib do
          signature "sig"
          signature "vendor/types"
          check "lib"
        end
      STEEP
      File.write(File.join(root, "lib/sample.rb"), <<~'APP')
        class Editor
          ACTIONS = []
          LOCAL = true
          def actions = ACTIONS
          def ordinary = "typed"
        end
      APP
      dependency = File.join(root, "vendor/types/editor.rbs")
      File.write(dependency, "class Editor\n  ACTIONS: Array[Symbol]\nend\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      file = File.join(root, "sig/sigfactory/editor.rbs")
      text = File.read(file)
      refute_includes text, "ACTIONS:"
      assert_includes text, "LOCAL: untyped"
      assert_match(/def ordinary: .* -> ::String$/, text)
      assert_match(/def actions: .* -> ::Array\[::Symbol\]$/, text)
      File.write(dependency, "class Editor\n  ACTIONS: String\nend\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      assert_match(/def actions: .* -> ::String$/, File.read(file))
      File.write(dependency, "class Editor\nend\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      assert_includes File.read(file), "ACTIONS: untyped"
    end
  end
end

# frozen_string_literal: true

require "test_helper"
require "rbs"
require "sigfactory/assigned"

class ParentLookupTest < Minitest::Test
  SOURCE = <<~'APP'
    module F3
      class Dumper
        def label = "outer"
      end
      module Adapters
        class Dumper < Dumper
          def copy = label
        end
        class Child < Dumper
        end
      end
    end
  APP

  def test_the_class_being_defined_does_not_shadow_its_parent
    outlines = Sigfactory::Outline.of(SOURCE)
    known = outlines.map(&:name)
    parents = outlines.to_h do |outline|
      [outline.name, Sigfactory::Signatures.resolved(outline, ->(name) { known.include?(name) }).superclass]
    end
    assert_equal "F3::Dumper", parents.fetch("F3::Adapters::Dumper")
    assert_equal "F3::Adapters::Dumper", parents.fetch("F3::Adapters::Child")
    code = Sigfactory::Assigned::Code.new("lib/f3.rb" => SOURCE)
    assert_equal %w[::F3::Adapters::Child ::F3::Adapters::Dumper ::F3::Dumper], code.chain("::F3::Adapters::Child")
  end

  def test_plain_project_emits_an_acyclic_ancestor
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "lib"))
      File.write(File.join(root, "sample.gemspec"), "Gem::Specification.new { |s| s.name = 'sample' }")
      File.write(File.join(root, "lib/sample.rb"), SOURCE)
      status, _, err = Shop.sigfactory(root, "init")
      assert_equal 0, status, err
      File.write(File.join(root, "config/sigfactory.rb"), "Sigfactory.types_from_bodies = true\n")
      status, _, err = Shop.sigfactory(root, "rbs")
      assert_equal 0, status, err
      text = Dir.glob(File.join(root, "sig/sigfactory/**/*.rbs")).map { File.read(_1) }.join
      assert_includes text, "class ::F3::Adapters::Dumper < ::F3::Dumper\n"
      assert_includes text, "class ::F3::Adapters::Child < ::F3::Adapters::Dumper\n"
      ruby = Module.new
      ruby.module_eval(SOURCE)
      assert_same ruby::F3::Dumper, ruby::F3::Adapters::Dumper.superclass
      loader = RBS::EnvironmentLoader.new
      loader.add(path: Pathname(root) / "sig/sigfactory")
      env = RBS::Environment.from_loader(loader).resolve_type_names
      child = RBS::DefinitionBuilder.new(env:).build_instance(RBS::TypeName.parse("::F3::Adapters::Child"))
      assert_equal "::F3::Dumper", child.methods.fetch(:label).defined_in.to_s
      assert_equal "::F3::Adapters::Dumper", child.methods.fetch(:copy).defined_in.to_s
    end
  end
end

# frozen_string_literal: true

# Compile invented views into a scratch tree. No Rails boot or checker
# is needed to hold the list of methods fixed across the two settings.
require "minitest/autorun"
require "hegel"
require "tmpdir"
require_relative "rename_templates"
require_relative "renamable"

class RenameTemplatesTest < Minitest::Test
  include Hegel::Syntax::Methods
  Facts = Data.define(:templates, :views, :check_templates)
  Template = Data.define(:path, :owner, :owners, :code, :locals, :undeclared_locals)

  def facts(paths)
    Facts.new(paths.map { Template.new(_1, nil, [], "order.total", nil, nil) }, [], true)
  end

  def test_compilation_keeps_the_same_methods_and_the_original_files
    Hegel.test(test_cases: 20, seed: 11) do |tc|
      count = tc.draw(integers(min_value: 0, max_value: 8))
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p("#{root}/app/receipts")
        File.write("#{root}/app/order.rb", "class Order; def total = 1; end")
        paths = count.times.map { "app/receipts/item#{_1}.html.erb" }
        paths.each { File.write("#{root}/#{_1}", "<%= order.total %>") }
        before = Renamable.defs(root)
        compiled = RenameTemplates.write(root, facts(paths))
        assert_equal paths.map { "#{_1}.rb" }, compiled
        assert_equal before, Renamable.defs(root, compiled.to_set)
        paths.each do |path|
          assert_equal "<%= order.total %>", File.read("#{root}/#{path}")
          assert_includes File.read("#{root}/#{path}.rb"), "order.total"
        end
      end
    end
  end

  def test_a_view_cannot_replace_a_source_file_or_write_through_a_link
    Dir.mktmpdir do |dir|
      root = "#{dir}/shop"
      Dir.mkdir(root)
      File.write("#{root}/order.rb", "class Order; end")
      File.symlink(dir, "#{root}/views")
      assert_raises(Errno::EEXIST) { RenameTemplates.write(root, facts(["order"])) }
      assert_raises(RuntimeError) { RenameTemplates.write(root, facts(["views/order"])) }
      assert_raises(RuntimeError) { RenameTemplates.write(root, facts(["../order"])) }
      refute File.exist?("#{dir}/order.rb")
      assert_equal "class Order; end", File.read("#{root}/order.rb")
    end
  end
end

# frozen_string_literal: true

# A controller gets an app helper from an explicit include or a parent.
# Check the resulting method calls without loading an application.

require "minitest/autorun"
require "hegel"
require_relative "chain"

class ControllerHelpersTest < Minitest::Test
  include Hegel::Syntax::Methods

  BASE = <<~RBS
    module ::ActionController
    end
    class ::ActionController::Base
    end
    class ::OrdersController < ::ActionController::Base
    end
    class ::ReturnsController < ::OrdersController
    end
    class ::BasketsController < ::ActionController::Base
    end
  RBS

  def files
    {
      "app/helpers/label_helper.rb" => "module LabelHelper\n  def label(item) = item.to_s\nend\n",
      "app/controllers/orders_controller.rb" => "class OrdersController < ActionController::Base\n  include LabelHelper\nend\n",
      "app/controllers/returns_controller.rb" => "class ReturnsController < OrdersController\nend\n",
      "app/controllers/baskets_controller.rb" => "class BasketsController < ActionController::Base\nend\n"
    }
  end

  def test_only_the_controller_and_its_child_answer_label
    rbs, = Pipeline::Skeletons.render(files, BASE)
    assert_includes rbs, "class ::OrdersController\n  include ::LabelHelper\nend"
    assert_equal 1, rbs.scan("include ::LabelHelper").size
    assert_includes rbs, "def label: (untyped item) ?{ (?) -> untyped } -> untyped"
    probe = <<~RUBY
      OrdersController.new.label(1)
      ReturnsController.new.label(1)
      BasketsController.new.label(1)
      ReturnsController.new.label
    RUBY
    errors = Pipeline::Chain.measure({ "app/probe.rb" => probe }, rbs).fetch(:diagnostics)
    assert_equal [[3, "Ruby::NoMethod"], [4, "Ruby::InsufficientPositionalArguments"]],
                 errors.map { _1.values_at(:line, :id) }.sort
  end

  def test_a_nearer_class_hides_the_module_unless_the_include_names_the_root
    text = BASE + "class ::OrdersController::LabelHelper\nend\n"
    rbs, = Pipeline::Skeletons.render(files, text)
    refute_includes rbs, "include ::LabelHelper"
    source = files
    path = "app/controllers/orders_controller.rb"
    source[path] = source.fetch(path).sub("include LabelHelper", "include ::LabelHelper")
    rbs, = Pipeline::Skeletons.render(source, text)
    assert_includes rbs, "include ::LabelHelper"
  end

  def test_repeating_includes_or_changing_file_order_never_adds_another_copy
    Hegel.test(test_cases: 40, database: nil) do |tc|
      source = files
      path = "app/controllers/orders_controller.rb"
      count = tc.draw(integers(min_value: 0, max_value: 6))
      source[path] = source.fetch(path).sub("  include LabelHelper\n", "  include LabelHelper\n" * count)
      rbs, = Pipeline::Skeletons.render(source, BASE)
      reversed, = Pipeline::Skeletons.render(source.to_a.reverse.to_h, BASE)
      assert_equal rbs, reversed
      assert_equal [count, 1].min, rbs.scan("include ::LabelHelper").size
    end
  end
end

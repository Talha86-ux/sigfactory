# frozen_string_literal: true
# The call shapes whose result the strong parameters contract settles, read
# from the text, and the type they give a controller's def where the
# switch is on and the contract stands in the booted shop.
require_relative "test_helper"

class CallShapesTest < Minitest::Test
  def test_the_shapes_that_return_parameters_are_found_and_the_others_are_not
    text = <<~'RUBY'
      class Sample
        def chained = params.require(:order).permit(:note, :count)
        def named = params.require("order").permit(:note)
        def expected = params.expect(order: [:note, "count"])
        def splat = params.require(*keys).permit(:note)
        def listed = params.require([:order, :item]).permit(:note)
        def two_keys = params.expect(order: [:note], item: [:sku])
        def nested = params.expect(order: [:note, { tags: [] }])
        def array_of_hashes = params.expect(orders: [[:note]])
        def empty = params.expect(order: [])
        def scalar = params.expect(:id)
        def bare = params.permit(:note)
        def returned
          return params.require(:order).permit(:note) if ready?
          nil
        end
        def last_of_two
          note = 1
          params.require(:order).permit(:note)
        end
        def safe = params&.require(:order)&.permit(:note)
        def merged = params.require(:order).permit(:note).merge(by: 1).reverse_merge(at: 2)
        def merged_only = params.merge(by: 1)
      end
    RUBY
    found = Sigfactory::CallShapes.scan(text).to_h { [_1.line, _1.name] }
    assert_equal({ 2 => "require", 3 => "require", 4 => "expect", 17 => "require", 22 => "require" }, found)
  end

  def test_a_controller_def_ending_in_a_shape_returns_parameters_with_the_switch
    old = ENV["SIGFACTORY_CALL_SHAPES"]
    Dir.mktmpdir do |dir|
      Shop.copy(dir, database: true)
      File.write(File.join(dir, Sigfactory::Init::CONFIG), "\nSigfactory.types_from_bodies = true\n", mode: "a")
      config = File.join(dir, "config/application.rb")
      File.write(config, File.read(config).sub('require "rails"', "require \"rails\"\nrequire \"action_controller/railtie\""))
      FileUtils.mkdir_p(File.join(dir, "app/controllers"))
      File.write(File.join(dir, "app/controllers/orders_controller.rb"), <<~'APP')
        class OrdersController < ActionController::Base
          def show
            head :ok
          end

          private

          def order_params
            params.require(:order).permit(:note, :count)
          end

          def item_params
            params.expect(item: [:sku])
          end

          def both_params
            params.expect(order: [:note], item: [:sku])
          end

          def merged_params
            params.require(:order).permit(:note).merge(count: 1)
          end

          def listed_params
            params.require([:order, :item])
          end
        end
      APP
      arms = %w[0 1].map do |mode|
        ENV["SIGFACTORY_CALL_SHAPES"] = mode
        status, out, err = Shop.sigfactory(dir, "rbs")
        assert_equal 0, status, out + err
        File.read(File.join(dir, "sig/sigfactory/orders_controller.rbs"))
      end
      %w[order_params item_params both_params listed_params].each { assert_match(/def #{_1}: .* -> untyped$/, arms.first) }
      %w[order_params item_params merged_params].each { assert_match(/def #{_1}: .* -> ::ActionController::Parameters$/, arms.last) }
      %w[both_params listed_params].each { assert_match(/def #{_1}: .* -> untyped$/, arms.last) }
    end
  ensure
    ENV["SIGFACTORY_CALL_SHAPES"] = old
  end
end

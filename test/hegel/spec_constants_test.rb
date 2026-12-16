# frozen_string_literal: true

# Reading another file can rule a declaration out, in either file order.
require "test_helper"
require "hegel"
require "sigfactory/spec_constants"

class SpecConstantOrderTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_another_file_cannot_borrow_a_spec_constant
    Hegel.test(test_cases: 12, seed: 30) do |tc|
      name = tc.draw(sampled_from(%w[ORDER PARCEL DISCOUNT]))
      use = tc.draw(sampled_from([name, "puts #{name}", "#{name} = 3", "::#{name}"]))
      files = [["spec/order_spec.rb", "#{name} = 1\n#{name}"], ["spec/parcel_spec.rb", use]]
      files.permutation.each do |pair|
        index = Sigfactory::SpecConstants.new
        pair.each { |path, text| index.read(path, text) }
        assert_empty index.names
      end
    end
  end
end

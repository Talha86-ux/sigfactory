# frozen_string_literal: true

# A path must never hide metadata whose value is unknown. This checks
# the syntax alone, without loading a spec or an example group.
require "test_helper"
require "hegel"
require "sigfactory/specs"

class SpecGroupsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_only_a_missing_type_allows_inference
    Hegel.test(test_cases: 40, seed: 7) do |tc|
      size = tc.draw(integers(min_value: 0, max_value: 16))
      options = Array.new(size) { |index| "flag_#{index}: true" }
      ["type: kind", "**more", "type: :request, **more", "type: :helper", nil].each do |last|
        text = "RSpec.describe Order, #{[*options, last].compact.join(", ")} do\nend".sub("Order,  do", "Order do")
        group = Sigfactory::Specs.groups(Prism.parse(text).value, "spec/requests/order_spec.rb").fetch(0)
        assert_equal last.nil?, group.infer
        last == "type: :helper" ? assert_equal("helper", group.type) : assert_nil(group.type)
      end
    end
  end
end

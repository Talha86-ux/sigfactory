# frozen_string_literal: true

# Only a single literal choice on the configuration parameter selects
# the adapter. Neither the helper nor its configuration block runs here.
require "test_helper"
require "hegel"
require "sigfactory/specs"

class MockChoiceTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_the_choice_belongs_to_the_configuration_parameter
    Hegel.test(test_cases: 60, seed: 23) do |tc|
      prefix = tc.draw(sampled_from(["", "c = other; "]))
      receiver = tc.draw(sampled_from(%w[c other]))
      arg = tc.draw(sampled_from(%w[:rspec :nothing choice]))
      suffix = tc.draw(sampled_from(["", " if enabled", "; c.mock_with :rspec"]))
      source = "RSpec.configure { |c| #{prefix}#{receiver}.mock_with #{arg}#{suffix} }"
      expected = prefix.empty? && receiver == "c" && arg == ":rspec" && suffix.empty? ? :rspec : :unknown
      assert_equal expected, Sigfactory::Specs.mock_choice(Prism.parse(source).value), source
    end
  end
end

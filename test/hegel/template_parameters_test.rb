# frozen_string_literal: true

# A template header must keep the first column of the body in place
# and leave a block named by the template alone.
require "test_helper"
require "hegel"
require "sigfactory/templates"

class TemplateParametersTest < Minitest::Test
  include Hegel::Syntax::Methods

  def test_an_anonymous_block_keeps_the_width_and_every_explicit_name
    Hegel.test(test_cases: 40, seed: 7) do |tc|
      fields = tc.draw(integers(min_value: 0, max_value: 8)).times.map { "item#{_1}:" }
      named = tc.draw(booleans)
      fields << "&receipt" if named
      locals = fields.join(",\n")
      reader = Sigfactory::Templates
      header = reader.parameters(locals, "yield if block_given?")
      original = reader.parameters(locals, "yield")
      assert_equal original.bytesize, header.bytesize
      assert_equal original, reader.parameters(locals, "_.call if block_given?")
      assert_equal named ? original : original.delete_suffix("_") + " ", header
      assert Prism.parse("def shop(#{header}); yield if block_given?; end").success?
    end
  end
end

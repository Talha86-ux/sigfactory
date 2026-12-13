# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_constants"

class PortableConstantsTest < Minitest::Test
  def render(initializer, extra: "")
    files = { "app/models/item.rb" => "class Item < ApplicationRecord\nSAMPLES = #{initializer}\nend\n#{extra}" }
    PortableConstants.render(files, [{ owner: "Item" }], "")
  end

  def test_literal_and_frozen_containers
    assert_includes render("1").first, "::Item::SAMPLES: ::Integer"
    assert_includes render("['red', 'blue'].freeze").first, "::Array[::String]"
    assert_includes render("{a: 2}.freeze").first, "::Hash[::Symbol, ::Integer]"
    ["['red']", "['red', 2].freeze", "[*other].freeze", "{**other}.freeze", "load_samples"].each do |source|
      text, facts = render(source)
      assert_empty text
      assert_equal "unsupported initializer", facts[:rows].first[:reason]
    end
  end

  def test_rejects_other_writes
    ["Item::SAMPLES = 9", "Item::SAMPLES ||= 9", "Item::SAMPLES, Flag = 9, true",
     "Item.const_set(:SAMPLES, 9)", "Item.send(:remove_const, :SAMPLES)", "Item.const_set(name, 9)",
     "Item.private_constant :SAMPLES"].each do |code|
      text, facts = render("['red'].freeze", extra: code)
      assert_empty text, code
      assert_nil facts[:rows].first[:type]
    end
  end
end

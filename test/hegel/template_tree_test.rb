# frozen_string_literal: true

# The handler gives Reflect a method body. A yield anywhere in it
# must leave every render, local and constant at its own position.
# Render lookup follows the view's prefixes in order.
require "test_helper"
require "hegel"
require "sigfactory/reflect"

class TemplateTreeTest < Minitest::Test
  include Hegel::Syntax::Methods

  def contains?(node, token)
    node == token || (node.is_a?(Array) && node.any? { contains?(_1, token) })
  end

  def test_the_first_prefix_with_a_partial_wins
    Hegel.test(test_cases: 40, seed: 9) do |tc|
      folders = %w[orders store application]
      paths = folders.reverse.filter_map { |folder| "#{folder}/_label" if tc.draw(booleans) }.to_set
      reader = Sigfactory::Reflect
      assert_equal paths.to_a.last(1), reader.partial_paths("label", folders, paths)
      assert_equal paths, reader.partial_paths("label", nil, paths).to_set
      assert_empty reader.partial_paths("shared/label", folders, paths)
    end
  end

  def test_a_yield_keeps_the_names_and_their_positions
    reader = Sigfactory::Reflect
    Hegel.test(test_cases: 60, seed: 7) do |tc|
      lines = Array.new(tc.draw(integers(min_value: 1, max_value: 6))) { "yield if block_given?" }
      line = tc.draw(integers(min_value: 0, max_value: lines.size))
      column = tc.draw(integers(min_value: 0, max_value: 12))
      lines.insert(line, " " * column + 'render "orders/total", order: order, currency: Shop::Currency')
      tree = reader.template_tree(lines.join("\n"))
      assert_equal ["orders/total"], reader.partial_names(tree, bare: true)
      assert_equal ["order"], reader.bare_names(tree)
      assert_equal ["Shop::Currency"], reader.constant_paths(tree)
      assert contains?(tree, [:@ident, "render", [line + 1, column]])
    end
  end
end

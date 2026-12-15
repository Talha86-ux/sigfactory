# frozen_string_literal: true

# Check conditional update domains.
require "minitest/autorun"
require_relative "update_keyword_sets"

class UpdateKeywordSetsTest < Minitest::Test
  def test_known_keys_only
    calls = UpdateKeywordSets.calls("app/a.rb" => <<~RUBY)
      a.update!(name: "A", count: 1)
      a.update!(**values)
      update!(values)
      a.update(count: 1, **more)
    RUBY
    assert_equal [%w[count name]], calls.map { _1[:keys] }
    model = { blocked: [], columns: [{ name: "name", type: "::String?", required: true },
                                     { name: "count", type: "::Integer?", required: false }] }
    assert_equal ["count: ::Integer?", "name: ::String"], UpdateKeywordSets.arguments(model, %w[count name])
    assert_nil UpdateKeywordSets.arguments(model, %w[other])
    assert_nil UpdateKeywordSets.arguments(model.merge(blocked: ["name="]), %w[name])
    assert_equal ["mode: untyped"], UpdateKeywordSets.arguments(model.merge(columns: [{ name: "mode", type: nil, required: true }]), %w[mode])
  end

  def test_a_model_that_updates_itself_from_a_hash_keeps_update_untyped
    files = {
      "app/models/leaf.rb" => "class Leaf < ApplicationRecord\n  include Editable\nend\n",
      "app/models/leaf/editable.rb" => "module Leaf::Editable\n  def edit(params) = update!(params)\nend\n",
      "app/models/book.rb" => "class Book < ApplicationRecord\n  def rename = update!(title: \"x\")\nend\n"
    }
    assert_equal ["app/models/leaf/editable.rb"], UpdateKeywordSets.open_paths(files)
    leaf = { owner: "Leaf", path: "app/models/leaf.rb" }
    assert_equal %w[app/models/leaf/editable.rb app/models/leaf.rb], UpdateKeywordSets.model_paths(files, leaf)
    models = [leaf, { owner: "Book", path: "app/models/book.rb" }].map do
      _1.merge(blocked: [], columns: [{ name: "title", type: "::String?", required: true }])
    end
    flow, = UpdateKeywordSets.render(files, { models: }, "")
    assert_includes flow, "class ::Book\n  def update!: (title: ::String) -> true?"
    refute_includes flow, "class ::Leaf\n"
  end
end

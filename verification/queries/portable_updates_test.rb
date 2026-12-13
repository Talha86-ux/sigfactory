# frozen_string_literal: true

# Check conditional update domains and reject incomplete evidence about
# the owner of a parameter used in an association predicate.
require "minitest/autorun"
require_relative "portable_updates"
require_relative "../application/portable_predicates"

class PortableUpdatesTest < Minitest::Test
  def test_known_keys_only
    calls = PortableUpdates.calls("app/a.rb" => <<~RUBY)
      a.update!(name: "A", count: 1)
      a.update!(**values)
      update!(values)
      a.update(count: 1, **more)
    RUBY
    assert_equal [%w[count name]], calls.map { _1[:keys] }
    model = { blocked: [], columns: [{ name: "name", type: "::String?", required: true },
                                     { name: "count", type: "::Integer?", required: false }] }
    assert_equal ["count: ::Integer?", "name: ::String"], PortableUpdates.arguments(model, %w[count name])
    assert_nil PortableUpdates.arguments(model, %w[other])
    assert_nil PortableUpdates.arguments(model.merge(blocked: ["name="]), %w[name])
    assert_equal ["mode: untyped"], PortableUpdates.arguments(model.merge(columns: [{ name: "mode", type: nil, required: true }]), %w[mode])
  end

  def test_a_model_that_updates_itself_from_a_hash_keeps_update_untyped
    files = {
      "app/models/leaf.rb" => "class Leaf < ApplicationRecord\n  include Editable\nend\n",
      "app/models/leaf/editable.rb" => "module Leaf::Editable\n  def edit(params) = update!(params)\nend\n",
      "app/models/book.rb" => "class Book < ApplicationRecord\n  def rename = update!(title: \"x\")\nend\n"
    }
    assert_equal ["app/models/leaf/editable.rb"], PortableUpdates.open_paths(files)
    leaf = { owner: "Leaf", path: "app/models/leaf.rb" }
    assert_equal %w[app/models/leaf/editable.rb app/models/leaf.rb], PortableUpdates.model_paths(files, leaf)
    models = [leaf, { owner: "Book", path: "app/models/book.rb" }].map do
      _1.merge(blocked: [], columns: [{ name: "title", type: "::String?", required: true }])
    end
    flow, = PortableUpdates.render(files, { models: }, "")
    assert_includes flow, "class ::Book\n  def update!: (title: ::String) -> true?"
    refute_includes flow, "class ::Leaf\n"
  end

  def infer(expr)
    node = PortableSchema.parse("def lookup(person) = #{expr}").first
    model = { owner: "Book", associations: [{ name: "notes", kind: :has_many, type: "Rows", target: "Note" }] }
    models = {
      "Note" => { owner: "Note", columns: [{ name: "text", type: "::String?" }, { name: "author_id", type: "::Integer?" }],
                  associations: [{ name: "author", kind: :belongs_to, type: "::Author?", target: "Author", foreign_key: "author_id" }] },
      "Author" => { owner: "Author", columns: [{ name: "id", type: "::Integer?" }] }
    }
    PortablePredicates.infer(node, model, models)
  end

  def test_evidence_precedes_naming
    query = "notes.find { |n| n.author_id == person.id }&.text"
    row = infer(query)
    assert_equal "Author", row[:parameter]
    assert_equal "::String?", row[:result]
    assert_equal "bool", infer("notes.any? { |n| n.author_id == person.id }")[:result]
    assert_nil infer(query.sub("author_id", "book_id"))
    assert_nil infer(query.sub("person.id", "n.id"))
    assert_nil infer(query.sub("person.id", "person.code"))
    assert_nil infer(query.sub("&.", "."))
    assert_nil infer(query.sub("|n| n", "_1"))
  end
end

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

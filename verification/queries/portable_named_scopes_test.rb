# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_named_scopes"

class PortableNamedScopesTest < Minitest::Test
  def parsed(body, reserved = [])
    call = PortableSchema.parse(body).first
    PortableNamedScopes.scope(call, "Parcel", { "sent_at" => "::Time?", "owner" => "::Owner?" }, ["sent_at"], reserved)
  end

  def test_infers_scope_with_literal_filter_and_sorting_method
    row = parsed("scope :sent, -> { where.not(sent_at: nil) } do\n  def newest = order(sent_at: :desc)\nend")
    assert_equal({ operation: "where.not", fields: ["sent_at"] }, row.fetch(:filter))
    assert_equal [{ name: "newest", order: { "sent_at" => "desc" }, line: 2 }], row.fetch(:methods)
  end

  def test_leaves_dynamic_or_unsupported_scopes_unresolved
    # A body no filter reads is a plain scope; the checker holds it to the query.
    assert_equal [true, 0], parsed("scope :sent, -> { nil }").values_at(:plain, :arity)
    assert_nil parsed("scope :sent, -> { where.not(sent_at: nil) }", ["sent"])
    assert_nil parsed("scope :sent, -> { where.not(sent_at: nil) } do\n  def newest = order(owner: :desc)\nend")
    assert_nil parsed("scope :sent, -> { where.not(sent_at: nil) } do\n  def where = order(sent_at: :desc)\nend", ["where"])
  end
end

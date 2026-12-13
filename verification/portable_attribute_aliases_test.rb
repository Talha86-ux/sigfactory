# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_attribute_aliases"

class PortableAttributeAliasesTest < Minitest::Test
  def scan(source)
    klass = PortableSchema.parse("class Entry\n#{source}\nend").first
    model = { columns: [{ name: "note", type: "::String?", kind: :text }], blocked: [], associations: [] }
    PortableAttributeAliases.scan(model, klass, { "attribute_alias" => { "reserved" => ["class"] } })
  end

  def test_recovers_a_direct_attribute_alias_without_following_alias_chains
    rows = scan("alias_attribute :remark, :note\nalias_attribute :other, :remark")
    assert_equal [["remark", "note"]], rows.map { _1.values_at(:name, :column) }
  end

  def test_rejects_shadowed_and_defined_names
    assert_empty scan("alias_attribute :remark, :note\n  def remark=(value); end")
    assert_empty scan("alias_attribute :class, :note")
    assert_empty scan("alias_attribute :note, :remark")
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require_relative "portable_enum"

class PortableEnumTest < Minitest::Test
  def contracts(body, kind: :string)
    klass = PortableSchema.parse("class Parcel\n#{body}\nend").first
    PortableEnum.contracts(klass, columns: [{ name: "phase", kind: }])
  end

  def test_distinguishes_decoded_labels_from_assignment_and_query_values
    row = contracts('enum :phase, { ready: "r", packed: "p" }, default: :ready').fetch(0)
    assert_equal({ "ready" => "r", "packed" => "p" }, row.fetch(:mapping))
    assert_equal '("ready" | "packed")?', row.fetch(:read)
    assert_includes row.fetch(:write), '"p"'
    assert_equal "::String | ::Symbol | nil", row.fetch(:query)
    assert_equal ":ready", row.fetch(:default)
  end

  def test_integer_arrays_preserve_labels_and_positional_codes
    row = contracts('enum :phase, %i[ready packed], default: :ready', kind: :integer).fetch(0)
    assert_equal({ "ready" => 0, "packed" => 1 }, row.fetch(:mapping))
    assert_equal "[:ready, :packed]", row.fetch(:definition)
    assert_includes row.fetch(:write), " | 0 | 1 | nil"
    assert_equal "::String | ::Symbol | ::Integer | nil", row.fetch(:query)
    assert_empty contracts('enum :phase, %i[ready packed]')
    assert_empty contracts('enum :phase, [:ready, "packed"]', kind: :integer)
  end

  def test_shared_storage_codes_keep_distinct_label_types
    row = contracts('enum :phase, { ready: 20, packed: 20, recalled: -4 }, default: 20', kind: :bigint).fetch(0)
    assert_equal({ "ready" => 20, "packed" => 20, "recalled" => -4 }, row.fetch(:mapping))
    assert_equal '("ready" | "packed" | "recalled")?', row.fetch(:read)
    assert_equal "20", row.fetch(:default)
    assert_equal({ "ready" => "r", "packed" => "r" },
      contracts('enum :phase, { ready: "r", packed: "r" }').fetch(0).fetch(:mapping))
  end

  def test_leaves_ambiguous_labels_and_other_coders_unresolved
    assert_empty contracts('enum :phase, { ready: "r", ready: "s" }')
    assert_empty contracts('enum :phase, { ready: "r", packed: 3 }', kind: :integer)
    assert_empty contracts("enum :phase, { ready: \"r\" }\nattribute :phase, MyType.new")
    assert_empty contracts("enum :phase, { ready: \"r\" }\ndef phase = :sentinel")
  end
end

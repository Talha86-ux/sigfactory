# frozen_string_literal: true

# Holds the certificate of the enum member contract to what it is for: it
# accepts the members the contract writes, and refuses a reader that
# leaves out a label, a writer or an `enum` call that differs from the
# mapping, and a pluck that reads another type, also for an enum of 60
# labels. Each case runs `certify` and Lean on a made-up output folder,
# so it needs `lean` and no application.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "enum_members"

class EnumMembersCertificateTest < Minitest::Test
  include Contracts::ContractCase

  def enum(mapping, storage)
    labels = mapping.keys.map(&:dump)
    input = (labels + mapping.keys.map { _1.to_sym.inspect } + mapping.values.map(&:inspect)).uniq
    definition = "{ #{mapping.map { |label, code| "#{label}: #{code.inspect}" }.join(', ')} }"
    { name: "phase", mapping:, storage:, definition:, read: "(#{labels.join(' | ')})?", write: (input + ["nil"]).join(" | "), default: nil }
  end

  def signatures(enum)
    <<~RBS
      class ::Parcel
        def phase: () -> #{enum.fetch(:read)}
        def phase=: (#{enum.fetch(:write)}) -> void
        def self.enum: (:phase, #{enum.fetch(:definition)}) -> void
      end
      interface ::Parcel::_Query
        def pluck: (:phase) -> ::Array[#{enum.fetch(:read)}]
      end
    RBS
  end

  def certify(enum, text = signatures(enum)) =
    certified("enum_members", report: { models: [{ name: "Parcel", probed: true, enums: [enum] }] }, signatures: text)

  STRING = { "ready" => "r", "packed" => "p" }.freeze
  INTEGER = { "first_stop" => 20, "final_stop" => 20, "recalled" => -4 }.freeze

  def test_the_written_members_are_accepted
    assert_equal [true, ""], certify(enum(STRING, "string"))
    assert_equal [true, ""], certify(enum(INTEGER, "integer"))
  end

  def test_changed_members_are_refused
    written = enum(STRING, "string")
    text = signatures(written)
    [text.sub('def phase: () -> ("ready" | "packed")?', 'def phase: () -> ("ready")?'),
      text.sub("| \"p\" | nil) -> void", "| nil) -> void"),
      text.sub('packed: "p" }) -> void', 'packed: "x" }) -> void'),
      text.sub('::Array[("ready" | "packed")?]', "::Array[::String]")].each do |changed|
      refute_equal text, changed
      assert_raises(RuntimeError) { certify(written, changed) }
    end
  end

  def test_only_nil_and_string_labels_are_read
    assert_equal %w[a b], Contracts::EnumMembers.labels(RBS::Parser.parse_type('("a" | "b")?'))
    ['"a" | "b"', '("a" | :b)?', "String?", "untyped"].each do |type|
      assert_raises(RuntimeError) { Contracts::EnumMembers.labels(RBS::Parser.parse_type(type)) }
    end
  end

  # An enum of 60 labels: one mapping in one theorem.
  def test_an_enum_of_many_labels_is_accepted
    many = (1..60).to_h { ["label_#{_1}", "code_#{_1}"] }
    assert_equal [true, ""], certify(enum(many, "string"))
    many = (1..60).to_h { ["label_#{_1}", _1 % 7] }
    assert_equal [true, ""], certify(enum(many, "integer"))
  end
end

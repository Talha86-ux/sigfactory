# frozen_string_literal: true

# What the contract puts on the sheets of made-up parcel models: an enum's
# reader, writer, and `enum` call, several enums of one model as overloads
# of one `enum`, and nothing for a model with no enum.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "enum_members"
require_relative "../../../../queries/portable_model_sheet"

class EnumMembersTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::EnumMembers::SEEN

  def sheet(body, name: "Parcel", overridden: "")
    klass = PortableSchema.parse("class #{name} < ApplicationRecord\n#{body}\n#{overridden}\nend").first
    columns = [{ name: "phase", type: "::String?", kind: :string }, { name: "stage", type: "::Integer?", kind: :integer }]
    model = { columns:, blocked: [], associations: [] }
    PortableModelSheet.new(name, model, klass).tap { _1.found(enums: PortableEnum.contracts(klass, model)) }
  end

  def test_an_enum_gets_its_reader_writer_and_declaration
    parcel = sheet('enum :phase, { ready: "r", packed: "p" }, default: "ready"')
    text, report = written("enum_members", models: [parcel], sources: {}, seen: SEEN)
    assert_equal "", text
    assert_equal "  def phase: () -> (\"ready\" | \"packed\")?\n" \
      "  def phase=: (\"ready\" | \"packed\" | :ready | :packed | \"r\" | \"p\" | nil) -> void\n" \
      "  def self.enum: (:phase, { ready: \"r\", packed: \"p\" }, default: \"ready\") -> void\n", parcel.members(:model)
    assert_equal [{ name: "Parcel", probed: true, enums: [parcel.facts.fetch(:enums).first.slice(*Contracts::EnumMembers::KEPT)] }],
      report.fetch(:models)
  end

  def test_two_enums_share_one_declaration
    parcel = sheet("enum :phase, { ready: \"r\" }\nenum :stage, %i[queued dispatched]")
    written("enum_members", models: [parcel], sources: {}, seen: SEEN)
    members = parcel.members(:model)
    assert_includes members, "  def self.enum: (:phase, { ready: \"r\" }) -> void\n    | (:stage, [:queued, :dispatched]) -> void\n"
    assert_includes members, "  def stage: () -> (\"queued\" | \"dispatched\")?\n"
  end

  def test_a_model_with_its_own_create_is_not_probed
    parcel = sheet("enum :stage, %i[queued]", overridden: "def self.create!(*) = nil")
    _, report = written("enum_members", models: [parcel], sources: {}, seen: SEEN)
    refute report.fetch(:models).first.fetch(:probed)
  end

  def test_a_model_with_no_enum_gets_nothing
    parcel = sheet("")
    _, report = written("enum_members", models: [parcel], sources: {})
    assert_equal "", parcel.members(:model)
    assert_equal [], report.fetch(:models)
  end
end

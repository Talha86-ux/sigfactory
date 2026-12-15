# frozen_string_literal: true

# What the contract says on made-up models: a belongs_to reader on a NOT
# NULL key that the schema's foreign key points at the target's table
# gives the target once saved; a key that may hold NULL, a key with no
# foreign key, a scope, a target with a default scope or one no booted
# copy saw, and a reader the stages wrote otherwise are not named; and it
# says nothing when no conformance ran. It adds no signature in any case.
# The schema reader's part, the foreign key on the column, is at the end.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_schema"
require_relative "saved_belongs_to_readers"

class SavedBelongsToReadersTest < Minitest::Test
  include Contracts::ContractCase

  TEXT = "class ::Slip\nend\n"

  def edge(name, target, **more) = { kind: :belongs_to, name:, target:, foreign_key: "#{name}_id", key_table: "slips", type: "::#{target}?", **more }
  def key(name, required: true, references: nil) = { name: "#{name}_id", kind: :bigint, type: "::Integer?", required:, references: }.compact

  def models
    [{ owner: "Slip", table: "slips", columns: [
       key("holder", references: "holders"), key("desk", references: "desks"), key("note", required: false, references: "notes"),
       key("tray"), key("lamp", references: "lamps"), key("seal", references: "seals"), key("stamp", references: "stamps"), key("box", references: "holders")
     ], associations: [
       edge("holder", "Holder"),
       edge("desk", "Desk", scoped: true),
       edge("note", "Note"),
       edge("tray", "Tray"),
       edge("lamp", "Lamp"),
       edge("seal", "Seal"),
       edge("stamp", "Stamp", type: "::Stamp::Id?"),
       # The key points at another table than the target's.
       edge("box", "Box")
     ] },
     { owner: "Holder", table: "holders", columns: [], associations: [], default_scoped: false },
     { owner: "Desk", table: "desks", columns: [], associations: [], default_scoped: false },
     { owner: "Note", table: "notes", columns: [], associations: [], default_scoped: false },
     { owner: "Tray", table: "trays", columns: [], associations: [], default_scoped: false },
     # A default scope can hide the target; no booted copy says nothing.
     { owner: "Lamp", table: "lamps", columns: [], associations: [], default_scoped: true },
     { owner: "Seal", table: "seals", columns: [], associations: [] },
     { owner: "Stamp", table: "stamps", columns: [], associations: [], default_scoped: false },
     { owner: "Box", table: "boxes", columns: [], associations: [], default_scoped: false }]
  end

  def test_a_guarded_reader_gives_the_target_once_saved
    text, report = written("saved_belongs_to_readers", text: TEXT, report: { models: }, sources: {}, seen: { guards: %w[not_null foreign_key] })
    assert_equal TEXT, text
    assert_equal [{ owner: "::Slip", reader: "holder", written: "::Holder?", gives: "::Holder",
                    because: "slips.holder_id is NOT NULL and has a foreign key to holders" }], report.fetch(:saved)
    assert_equal [{ model: "Slip", reader: "holder", target: "Holder" }], report.fetch(:readers)
  end

  def test_a_run_with_no_such_reader_says_nothing
    assert_equal [TEXT, {}], written("saved_belongs_to_readers", text: TEXT, report: { models: models.drop(1) })
  end

  def test_no_conformance_leaves_every_reader_as_it_is
    assert_equal [TEXT, { unresolved: "no conformance ran" }], written("saved_belongs_to_readers", text: TEXT, report: { models: })
  end

  def test_a_conformance_that_saw_other_guards_stops_the_run
    error = assert_raises(RuntimeError) { written("saved_belongs_to_readers", text: TEXT, report: { models: }, sources: {}, seen: { guards: %w[not_null] }) }
    assert_match(/another value of guards/, error.message)
  end

  SCHEMA = <<~RUBY
    ActiveRecord::Schema[8.1].define(version: 1) do
      create_table "holders", force: :cascade do |t|
      end
      create_table "slips", force: :cascade do |t|
        t.bigint "holder_id", null: false
        t.bigint "keeper_id", null: false
        t.bigint "desk_id"
        t.bigint "lamp_id", null: false
        t.bigint "seal_id", null: false
        t.bigint "tray_id", null: false
        t.foreign_key "trays"
      end
      add_foreign_key "slips", "holders"
      add_foreign_key "slips", "holders", column: "keeper_id", on_delete: :cascade
      add_foreign_key "slips", "desks"
      add_foreign_key "slips", "lamps", validate: false
      add_foreign_key "slips", "seals", primary_key: "code"
    end
  RUBY

  def test_the_schema_reader_puts_each_foreign_key_on_its_column
    slips = PortableSchema.tables(SCHEMA).fetch("slips")
    assert_equal({ "holder_id" => "holders", "keeper_id" => "holders", "desk_id" => "desks", "tray_id" => "trays" },
      slips.filter_map { |name, column| [name, column[:references]] if column[:references] }.to_h)
  end
end

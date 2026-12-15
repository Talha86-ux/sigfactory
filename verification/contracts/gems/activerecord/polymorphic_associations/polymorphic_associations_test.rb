# frozen_string_literal: true

# What the contract says of the readers of a made-up scan: a polymorphic
# belongs_to reads some record or nil, its inverse reads the notes of
# its owner, and an inverse whose owner's id is not an integer stays
# without a type.

require "minitest/autorun"
require_relative "../../../contract_case"
require_relative "../../../../models/portable_scanned_model"
require_relative "polymorphic_associations"

class PolymorphicAssociationsTest < Minitest::Test
  include Contracts::ContractCase

  SEEN = Contracts::PolymorphicAssociations::SEEN.transform_keys(&:to_s)
  SCHEMA = <<~RUBY
    ActiveRecord::Schema.define do
      create_table "owners" do |t|
        t.string "name"
      end
      create_table "notes" do |t|
        t.integer "subject_id"
        t.string "subject_type"
      end
    end
  RUBY
  FILES = {
    "app/models/application_record.rb" => "class ApplicationRecord < ActiveRecord::Base; end",
    "app/models/owner.rb" => "class Owner < ApplicationRecord\n  has_many :notes, as: :subject\nend",
    "app/models/note.rb" => "class Note < ApplicationRecord\n  belongs_to :subject, polymorphic: true\nend"
  }.freeze

  # The scan, with the owner's id of the type a stage before gave it.
  def scan(key_type = "::Integer?", seen: SEEN)
    report = PortableSchema.scan(FILES, SCHEMA)
    report.fetch(:models).find { _1[:owner] == "Owner" }.fetch(:columns).find { _1[:name] == "id" }[:type] = key_type
    models = PortableScannedModel.all(report.fetch(:models), FILES, SCHEMA)
    text, noted = written("polymorphic_associations", files: FILES, models:, sources: {}, seen:)
    [text, noted, models.to_h { [_1.name, _1] }, report]
  end

  def test_a_polymorphic_reader_and_its_inverse
    text, report, models = scan
    assert_equal "::ActiveRecord::Base?", models.fetch("Note").association("subject").type
    notes = models.fetch("Owner").association("notes")
    assert_equal ["::Owner::_NotesPolymorphic", "Note", "subject"], [notes.type, notes[:target], notes[:polymorphic_as]]
    assert_equal %w[subject_id subject_type], report.fetch(:rows).last.values_at(:foreign_key, :foreign_type)
    assert text.start_with?("interface ::Owner::_NotesPolymorphic\n  def find: () { (::Note) -> boolish } -> ::Note?\n")
  end

  # An owner whose key is read with another type may store another
  # number than its id, so its inverse is not typed.
  def test_an_inverse_of_an_owner_with_another_key_stays_left
    text, report, models = scan("::Owner::Id?")
    assert_equal "::ActiveRecord::Base?", models.fetch("Note").association("subject").type
    notes = models.fetch("Owner").association("notes")
    assert_equal [nil, "unverified polymorphic key conversion"], [notes.type, notes.left]
    assert_equal "::Owner::Id?", report.fetch(:rows).last.fetch(:owner_key_type)
    assert_equal "", text
  end

  def test_nothing_is_said_without_the_conformance
    assert_raises(RuntimeError) { scan(seen: SEEN.merge("typed_key_forward" => false)) }
  end
end
